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
    private(set) var connected: Set<CodingAgent> = []
    private(set) var connectionErrors: [CodingAgent: String] = [:]
    /// AI sekmesine en son bakılan an.
    private var waitingSeenAt = Date.distantPast

    @ObservationIgnored var onAttention: ((AgentAttention) -> Void)?
    @ObservationIgnored private var server: AgentSocketServer?
    /// Ajan uygulamalarının penceresinde aynı anda tek iş: iki sohbete art arda yanıt/onay verilirse biri öbürünün sohbet
    /// değiştirmesine ya da yazısına karışmasın diye sırayla çalışır.
    @ObservationIgnored private var appQueue: Task<Void, Never>?

    /// İğnelenen kartlar sayılmaz, yer açmak için kaldırılmaz.
    private static let maxThreads = 8
    /// Yeni bildirimler iğnelilerin çok altında kalmasın.
    static let maxPins = 4

    private init() {}

    func start() {
        AgentDetector.shared.start()
        AntigravityBridge.refreshIfInstalled()
        ClaudeBridge.refreshScriptIfInstalled()
        CodexBridge.refreshIfInstalled()
        refreshConnection()
        let server = AgentSocketServer { [weak self] request in self?.handle(request) }
        server.start()
        self.server = server
    }

    // MARK: - Bağlantı

    func refreshConnection() {
        connected = []
        if AntigravityBridge.isInstalled { connected.insert(.antigravity) }
        if ClaudeBridge.isInstalled { connected.insert(.claudeCode) }
        if CodexBridge.isInstalled {
            connected.insert(.codex)
            // Ayarlar'a dönünce uyarı hemen kalksın, ilk olay beklenmesin.
            if !AppSettings.shared.codexHooksConfirmed, CodexBridge.isApproved {
                AppSettings.shared.codexHooksConfirmed = true
            }
        }
    }

    func setConnected(_ connected: Bool, agent: CodingAgent) {
        do {
            switch agent {
            case .antigravity: try connected ? AntigravityBridge.install() : AntigravityBridge.uninstall()
            case .claudeCode: try connected ? ClaudeBridge.install() : ClaudeBridge.uninstall()
            case .codex:
                try connected ? CodexBridge.install() : CodexBridge.uninstall()
                AppSettings.shared.codexHooksConfirmed = false
            }
            connectionErrors[agent] = nil
        } catch {
            connectionErrors[agent] = error.localizedDescription
        }
        refreshConnection()
    }

    // MARK: - Kartlar

    func dismissThread(_ id: AgentThread.ID) {
        update(id) { Self.release(&$0.steps) }
        threads.removeAll { $0.id == id }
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

    func update(_ id: AgentThread.ID, _ change: (inout AgentThread) -> Void) {
        guard let index = threads.firstIndex(where: { $0.id == id }) else { return }
        change(&threads[index])
    }

    /// Kartı bulur ya da açar, değiştirir ve en üste (iğnelenenlerin altına) taşır.
    func upsert(_ id: AgentThread.ID, agent: CodingAgent, _ change: (inout AgentThread) -> Void) {
        var thread = threads.first { $0.id == id } ?? AgentThread(id: id, agent: agent)
        change(&thread)
        thread.updated = .now
        threads.removeAll { $0.id == id }
        threads.append(thread)
        sortThreads()
        threads.filter { !$0.isPinned }.dropFirst(Self.maxThreads).forEach { dismissThread($0.id) }
    }

    func setName(_ id: AgentThread.ID, _ name: String) {
        update(id) { $0.name = name }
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
                    thread.closingQuestion = nil
                    if thread.replyDraft.trimmingCharacters(in: .whitespacesAndNewlines) == text { thread.replyDraft = "" }
                    Self.setPhase(.working, of: &thread)
                case .conversationNotFound:
                    thread.replyProblem = loc("NotchPoint bu sohbeti bulamadı; mesaj simgesine basıp uygulamada açabilirsin.")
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
                case .conversationNotFound: thread.stopProblem = loc("NotchPoint bu sohbeti bulamadı; mesaj simgesine basıp uygulamada açabilirsin.")
                case .failed, .draftInBox: thread.stopProblem = loc("Durdurulamadı, uygulamanın kendisinden durdur.")
                case .windowHidden: thread.stopProblem = loc("Pencere küçültülmüş ya da gizli.")
                case .notTrusted: AccessibilityAccess.shared.refresh()
                }
            }
        }
    }

    // MARK: - Gelen olaylar

    private func handle(_ request: AgentSocketRequest) {
        if request.path.hasPrefix("/claude/") {
            handleClaude(request)
        } else if request.path.hasPrefix("/codex/") {
            handleCodex(request)
        } else {
            handleGemini(request)
        }
    }
}
