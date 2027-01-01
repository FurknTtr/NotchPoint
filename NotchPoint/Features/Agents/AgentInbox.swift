//
//  AgentInbox.swift
//  NotchPoint
//

import AppKit

/// Ajanlardan gelen olaylar ve çentikteki sohbet kartları. Köprü betikleri yerel soketten bağlanır.
@Observable
final class AgentInbox {
    static let shared = AgentInbox()

    /// Sohbet başına bir kart: iğnelenenler en üstte (ilk iğnelenen önce), sonra en son değişen önce.
    private(set) var threads: [AgentThread] = []
    /// İzin ya da cevap bekleyen var mı.
    var hasWaiting: Bool { threads.contains(where: \.isWaiting) }
    /// AI sekmesine en son bakılan an.
    private var waitingSeenAt = Date.distantPast

    @ObservationIgnored var onAttention: ((AgentAttention) -> Void)?
    @ObservationIgnored private var server: AgentSocketServer?
    /// Ajan uygulamalarının penceresinde aynı anda tek iş: iki sohbete art arda yanıt/onay verilirse biri öbürünün sohbet
    /// değiştirmesine ya da yazısına karışmasın diye sırayla çalışır.
    @ObservationIgnored private var appQueue: Task<Void, Never>?
    /// Claude'un bıraktığı eski iç kimlik → aynı sohbetin kartı. Geç gelen olaylar da o karta düşer.
    @ObservationIgnored private var replacedIDs: [AgentThread.ID: AgentThread.ID] = [:]
    @ObservationIgnored private var detailTasks: [AgentThread.ID: Task<Void, Never>] = [:]

    /// Kartın son olayı ve uzun süre ses çıkmadığı için "Durdu" sayılanlar (`AgentInbox+Limit`).
    @ObservationIgnored var lastEvents: [AgentThread.ID: Date] = [:]
    @ObservationIgnored var silenced: Set<AgentThread.ID> = []

    /// Yeni bildirimler iğnelilerin çok altında kalmasın.
    static let maxPins = 4

    private init() {}

    func start() {
        AgentDetector.shared.start()
        AgentConnections.shared.start()
        let server = AgentSocketServer { [weak self] request in
            guard let self else { return }
            HookRouter.route(request, to: self)
        }
        server.start()
        self.server = server
        watchSilence()
    }

    // MARK: - Kartlar

    func dismissThread(_ id: AgentThread.ID) {
        // `update` değil: kalkmakta olan kart "bitti" sayılıp yer açmaya kalkmasın.
        if let index = threads.firstIndex(where: { $0.id == id }) { Self.release(&threads[index].steps) }
        threads.removeAll { $0.id == id }
        detailTasks.removeValue(forKey: id)?.cancel()
        lastEvents[id] = nil
        silenced.remove(id)
    }

    /// Adımları kaldırır; cevap bekleyen hook varsa boş döner, karar ajanın kendi penceresinde kalır.
    static func release(_ steps: inout [AgentStep]) {
        steps.forEach { $0.request?.reply(Data()) }
        steps = []
    }

    /// Kartın sohbetinin açık olduğu uygulamayı öne getirir.
    func open(_ thread: AgentThread) {
        switch thread.agent {
        case .antigravity:
            openInGemini(thread.id)
        case .claudeCode, .codex:
            // İki uygulama da oturumu kendi adresiyle açıyor, izin gerekmez (Claude'unki uygulamanın içinden okundu).
            if let session = thread.hostSessionID,
               let url = thread.agent == .codex ? Self.codexLink(session: session) : ClaudeMessenger.link(session: session),
               NSWorkspace.shared.open(url) { return }
            guard let id = thread.hostBundleID ?? thread.agent.hostBundleIDs.first,
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Ayarlarda renk seçerken çentik ışığının önizlemesi (kart eklenmez).
    func previewGlow(for agent: CodingAgent) {
        onAttention?(.preview(agent))
    }

    /// Olayın kimliğine düşen kart.
    func cardID(_ id: AgentThread.ID) -> AgentThread.ID {
        var id = id
        while let next = replacedIDs[id] { id = next }
        return id
    }

    func update(_ id: AgentThread.ID, _ change: (inout AgentThread) -> Void) {
        let id = cardID(id)
        guard let index = threads.firstIndex(where: { $0.id == id }) else { return }
        let wasSettled = threads[index].isSettled
        change(&threads[index])
        if !wasSettled, threads[index].isSettled { trimThreads() }
    }

    /// Uzun süredir ses çıkarmayan kart durmuş sayılır; saati son olayın saati, yeni durmuş gibi görünmesin.
    func markSilent(_ id: AgentThread.ID, since date: Date) {
        guard let index = threads.firstIndex(where: { $0.id == id }) else { return }
        Self.setPhase(.stopped, of: &threads[index])
        threads[index].phaseSince = date
        silenced.insert(id)
    }

    /// Kartı bulur ya da açar, değiştirir ve en üste (iğnelenenlerin altına) taşır.
    func upsert(_ id: AgentThread.ID, agent: CodingAgent, _ change: (inout AgentThread) -> Void) {
        let id = cardID(id)
        if !threads.contains(where: { $0.id == id }) { AgentLinks.shared.cardArrived(id) }
        var thread = threads.first { $0.id == id } ?? AgentThread(id: id, agent: agent)
        change(&thread)
        thread.updated = .now
        threads.removeAll { $0.id == id }
        threads.append(thread)
        sortThreads()
        loadDetails(thread)
    }

    /// Sohbetin adını ve onu kimin açtığını kendi uygulamasının kaydından okur. Yeni sohbette ad ilk mesajdan biraz sonra
    /// yazılıyor, bir süre yeniden bakılır; sonraki her olayda da tazelenir (uygulamada değiştirilmiş olabilir).
    private func loadDetails(_ thread: AgentThread) {
        let id = thread.id
        detailTasks[id]?.cancel()
        detailTasks[id] = Task { [weak self] in
            for attempt in 0..<14 {
                let title = await ThreadTitle.find(agent: thread.agent, id: id, transcript: thread.transcriptPath)
                let origin = await ThreadOrigin.find(agent: thread.agent, id: id, hostSession: thread.hostSessionID,
                                                     transcript: thread.transcriptPath)
                guard let self, !Task.isCancelled else { return }
                if let title { update(id) { if $0.title != title { $0.title = title } } }
                if let origin { apply(origin, to: id) }
                if let task = thread.spawnTask, let origin, origin.parent != nil { await showTask(task, from: origin, in: thread) }
                // Kime bağlı olduğu öğrenildikten sonra: ekibe girecek sohbet tek başına sayılıp başkasını düşürmesin.
                trimThreads()
                if title != nil, origin != nil { return }
                // Yeni sohbet ekibine geç girmesin diye önce sık bakılır; o arada tek başına duruyor.
                try? await Task.sleep(for: attempt < 5 ? .milliseconds(400) : .seconds(3))
                if Task.isCancelled { return }
            }
        }
    }

    /// Sohbeti bir ajan açtıysa ilk görev senin mesajın değil: açanın adıyla, uygulamanın eklediği açıklamalar olmadan yazar.
    private func showTask(_ task: String, from origin: ThreadOrigin, in thread: AgentThread) async {
        if let path = thread.transcriptPath, await !ClaudeTranscript.isFirstPrompt(task, path: path) { return }
        update(thread.id) {
            // Bu arada yeni bir mesaj gelmiş olabilir.
            guard $0.spawnTask == task else { return }
            $0.userMessage = task
            $0.messageSender = origin.parentName ?? thread.agent.name
        }
    }

    private func apply(_ origin: ThreadOrigin, to id: AgentThread.ID) {
        if threads.first(where: { $0.id == id })?.stableID != origin.stableID {
            update(id) { $0.stableID = origin.stableID }
            AgentLinks.shared.rename(id, to: origin.stableID)
        }
        if let parent = origin.parent { AgentLinks.shared.adopt(origin.stableID, by: parent) }
        mergeCards(of: origin.stableID, into: origin.currentID)
    }

    /// Claude sohbet sürerken iç kimliğini değiştirince yeni kimlik ayrı kart açıyordu, eskisi "Durdu" diye kalıyordu.
    /// Aynı sohbetin kartları bugünkünde birleşir; iğnen ve yazdığın taslak onunla gelir.
    private func mergeCards(of stableID: String, into currentID: AgentThread.ID) {
        let same = threads.filter { $0.stableID == stableID }
        guard same.count > 1, let kept = same.first(where: { $0.id == currentID }) ?? same.max(by: { $0.updated < $1.updated })
        else { return }
        for old in same where old.id != kept.id {
            update(kept.id) { thread in
                if thread.replyDraft.isEmpty { thread.replyDraft = old.replyDraft }
                thread.pinnedAt = [thread.pinnedAt, old.pinnedAt].compactMap(\.self).min()
                if thread.userMessage == nil {
                    thread.userMessage = old.userMessage
                    thread.messageSender = old.messageSender
                }
                thread.steps = old.steps + thread.steps
            }
            threads.removeAll { $0.id == old.id }
            detailTasks.removeValue(forKey: old.id)?.cancel()
            replacedIDs[old.id] = kept.id
        }
        sortThreads()
    }

    /// İğneler doluysa yeni iğneyle iğnesi kalkacak kart: en alttaki, yani son iğnelenen.
    var pinToReplace: AgentThread? {
        let pinned = threads.filter(\.isPinned)
        return pinned.count >= Self.maxPins ? pinned.last : nil
    }

    func togglePin(_ id: AgentThread.ID) {
        guard let thread = threads.first(where: { $0.id == id }) else { return }
        if !thread.isPinned, let old = pinToReplace { update(old.id) { $0.pinnedAt = nil } }
        update(id) { $0.pinnedAt = thread.isPinned ? nil : .now }
        sortThreads()
    }

    private func sortThreads() {
        threads.sort { first, second in
            switch (first.pinnedAt, second.pinnedAt) {
            case let (a?, b?): a < b
            case (nil, nil): first.updated > second.updated
            default: first.isPinned
            }
        }
    }

    static func setPhase(_ phase: AgentThread.Phase, of thread: inout AgentThread) {
        if thread.phase != phase {
            thread.phaseSince = .now
            thread.stopProblem = nil
            // Bağlı satırda sorun sorunun yerine yazıyor; eski turunki yeni soruyu örtmesin.
            thread.replyProblem = nil
        }
        thread.phase = phase
    }

    // MARK: - Bekleyenler

    /// Onay ya da cevap bekleyen ve daha bakılmamış işlerin ajanları (ilk isteyen önce); çentik onların renginde
    /// yavaşça yanıp söner.
    var unseenWaitingAgents: [CodingAgent] {
        let unseen = threads.flatMap { thread in thread.steps.map { (agent: thread.agent, date: $0.date) } }
            .filter { $0.date > waitingSeenAt }
            .sorted { $0.date < $1.date }
        return unseen.reduce(into: []) { if !$0.contains($1.agent) { $0.append($1.agent) } }
    }

    /// AI sekmesi ekrandayken çağrılır.
    func markWaitingSeen() {
        waitingSeenAt = .now
    }

    // MARK: - İzinler

    /// Çentikteki İzin ver / Reddet (Claude, Codex): bekleyen hook'a kararı yazar, ajan devam eder.
    func answerHook(thread threadID: AgentThread.ID, step stepID: AgentStep.ID, allow: Bool) {
        decideHook(threadID, stepID, allow
            ? ["behavior": "allow"]
            : ["behavior": "deny", "message": "The user denied this in NotchPoint."])
    }

    /// `PermissionRequest` kararı; Claude Code ve Codex aynı biçimi kullanıyor.
    func decideHook(_ threadID: AgentThread.ID, _ stepID: AgentStep.ID, _ decision: [String: Any]) {
        update(threadID) { thread in
            guard let index = thread.steps.firstIndex(where: { $0.id == stepID }) else { return }
            let answer = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
            let data = (try? JSONSerialization.data(withJSONObject: answer)) ?? Data()
            thread.steps.remove(at: index).request?.reply(data)
        }
    }

    // MARK: - Yanıtla

    func setReplyDraft(_ id: AgentThread.ID, _ text: String) {
        update(id) { $0.replyDraft = text }
    }

    /// Yazılan mesajı o sohbete gönderir. Kart kalır: mesajın görünür, ajan "Çalışıyor", cevap gelince
    /// aynı kartta eskisinin yerine geçer.
    func sendReply(_ id: AgentThread.ID) {
        guard let thread = threads.first(where: { $0.id == id }) else { return }
        send(thread.replyDraft, to: thread)
    }

    /// `text`: yanıt çubuğundaki yazı ya da tur sonu sorusunun seçeneği.
    func send(_ text: String, to thread: AgentThread) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let id = thread.id
        guard let pid = AppAX.pid(Self.appBundleID(thread.agent)) else {
            update(id) { $0.replyProblem = loc("Uygulama açık değil.") }
            return
        }
        update(id) {
            $0.isSending = true
            $0.replyProblem = nil
        }
        enqueue { [self] in
            let outcome = switch thread.agent {
            case .claudeCode: await ClaudeMessenger.send(text, toSession: thread.hostSessionID ?? "",
                                                         transcript: thread.transcriptPath, pid: pid)
            case .antigravity: await GeminiMessenger.send(text, to: id, pid: pid)
            case .codex: await CodexMessenger.send(text, toSession: thread.hostSessionID ?? "", pid: pid)
            }
            update(id) { thread in
                thread.isSending = false
                switch outcome {
                case .sent:
                    thread.userMessage = text
                    thread.response = nil
                    thread.recap = nil
                    thread.closingQuestion = nil
                    if thread.replyDraft.trimmingCharacters(in: .whitespacesAndNewlines) == text { thread.replyDraft = "" }
                    Self.setPhase(.working, of: &thread)
                case .conversationNotFound:
                    thread.replyProblem = loc("NotchPoint bu sohbeti bulamadı; ⋯ içindeki Aç ile uygulamada açabilirsin.")
                case .draftInBox:
                    thread.replyProblem = loc("Uygulamanın mesaj kutusunda yazılmış bir taslak var; NotchPoint üzerine yazmadı.")
                case .failed:
                    thread.replyProblem = loc("Mesaj gönderilemedi, uygulamanın kendisinden gönder.")
                case .windowHidden:
                    thread.replyProblem = loc("Pencere küçültülmüş ya da gizli.")
                case .notTrusted:
                    AccessibilityAccess.shared.refresh()
                }
            }
        }
    }

    // MARK: - Seçenekli sorular (AgentQuestionView)

    func pickOption(thread threadID: AgentThread.ID, step stepID: AgentStep.ID, question: Int, option: Int) {
        updateStep(threadID, stepID) { step in
            var picked = step.picks[question] ?? []
            if !step.questions[question].allowsMultiple {
                picked = [option]
                step.typed[question] = nil
            } else if picked.remove(option) == nil {
                picked.insert(option)
            }
            step.picks[question] = picked
        }
    }

    /// Satırdaki düğme: tek soruda seçenek hem işaretlenir hem gönderilir.
    func answer(thread threadID: AgentThread.ID, step stepID: AgentStep.ID, option: Int) {
        pickOption(thread: threadID, step: stepID, question: 0, option: option)
        sendAnswers(thread: threadID, step: stepID)
    }

    func typeAnswer(thread threadID: AgentThread.ID, step stepID: AgentStep.ID, question: Int, text: String) {
        updateStep(threadID, stepID) { step in
            step.typed[question] = text
            // Tek seçimlik soruda kendi cevabın seçeneğin yerine geçer.
            if !text.isEmpty, !step.questions[question].allowsMultiple { step.picks[question] = nil }
        }
    }

    func showQuestion(thread threadID: AgentThread.ID, step stepID: AgentStep.ID, page: Int) {
        updateStep(threadID, stepID) { step in
            if step.questions.indices.contains(page) { step.page = page }
        }
    }

    /// Cevapları ajana iletir: Claude'da hook'a yazılır, Gemini'de kendi sorusuna basılır.
    func sendAnswers(thread threadID: AgentThread.ID, step stepID: AgentStep.ID) {
        guard let thread = threads.first(where: { $0.id == threadID }),
              let step = thread.steps.first(where: { $0.id == stepID }),
              !step.questions.indices.contains(where: { step.answer(to: $0).isEmpty }) else { return }
        switch thread.agent {
        case .claudeCode: sendClaudeAnswers(thread: threadID, step: step)
        case .antigravity: sendGeminiAnswers(thread: threadID, step: step)
        case .codex: break
        }
    }

    func updateStep(_ threadID: AgentThread.ID, _ stepID: AgentStep.ID, _ change: (inout AgentStep) -> Void) {
        update(threadID) { thread in
            guard let index = thread.steps.firstIndex(where: { $0.id == stepID }) else { return }
            change(&thread.steps[index])
        }
    }

    func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = appQueue
        appQueue = Task {
            await previous?.value
            await operation()
        }
    }

    /// Mesajın yazılacağı uygulama.
    private static func appBundleID(_ agent: CodingAgent) -> String {
        switch agent {
        case .claudeCode: ClaudeMessenger.bundleID
        case .antigravity: GeminiAX.bundleID
        case .codex: CodexMessenger.bundleID
        }
    }

    // MARK: - Durdur

    /// Ajanın kendi penceresindeki durdurma düğmesine basar; kart "Durdu" olur, yeniden yazılabilir.
    func stop(_ thread: AgentThread) {
        let id = thread.id
        guard let pid = AppAX.pid(Self.appBundleID(thread.agent)) else {
            update(id) { $0.stopProblem = loc("Uygulama açık değil.") }
            return
        }
        update(id) {
            $0.isStopping = true
            $0.stopProblem = nil
        }
        enqueue { [self] in
            let outcome = switch thread.agent {
            case .claudeCode: await ClaudeMessenger.stop(session: thread.hostSessionID ?? "", transcript: thread.transcriptPath, pid: pid)
            case .antigravity: await GeminiMessenger.stop(id, pid: pid)
            case .codex: await CodexMessenger.stop(session: thread.hostSessionID ?? "", pid: pid)
            }
            update(id) { thread in
                thread.isStopping = false
                // Bu arada kendiliğinden bitmiş olabilir.
                guard thread.phase == .working else { return }
                switch outcome {
                case .sent: Self.setPhase(.stopped, of: &thread)
                case .conversationNotFound: thread.stopProblem = loc("NotchPoint bu sohbeti bulamadı; ⋯ içindeki Aç ile uygulamada açabilirsin.")
                case .failed, .draftInBox: thread.stopProblem = loc("Durdurulamadı, uygulamanın kendisinden durdur.")
                case .windowHidden: thread.stopProblem = loc("Pencere küçültülmüş ya da gizli.")
                case .notTrusted: AccessibilityAccess.shared.refresh()
                }
            }
        }
    }
}
