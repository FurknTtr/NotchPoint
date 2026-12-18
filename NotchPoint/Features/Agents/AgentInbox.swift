//
//  AgentInbox.swift
//  NotchPoint
//

import AppKit

/// Ajanlardan gelen olaylar ve çentikteki sohbet kartları. Köprü betikleri yerel soketten bağlanır.
@Observable
final class AgentInbox {
    static let shared = AgentInbox()

    /// Sohbet başına bir kart, en son değişen önce.
    private(set) var threads: [AgentThread] = []
    private(set) var connected: Set<CodingAgent> = []
    private(set) var connectionErrors: [CodingAgent: String] = [:]

    @ObservationIgnored var onAttention: ((AgentAttention) -> Void)?
    @ObservationIgnored private var server: AgentSocketServer?
    /// Ajan uygulamalarının penceresinde aynı anda tek iş: iki sohbete art arda yanıt/onay verilirse biri öbürünün sohbet
    /// değiştirmesine ya da yazısına karışmasın diye sırayla çalışır.
    @ObservationIgnored private var appQueue: Task<Void, Never>?

    private static let maxThreads = 5

    private init() {}

    func start() {
        // Kartlardaki uygulama simgeleri için (LaunchServices, birkaç ms).
        AgentDetector.shared.refresh()
        AntigravityBridge.refreshScriptIfInstalled()
        ClaudeBridge.refreshScriptIfInstalled()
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
    }

    func setConnected(_ connected: Bool, agent: CodingAgent) {
        do {
            switch agent {
            case .antigravity: try connected ? AntigravityBridge.install() : AntigravityBridge.uninstall()
            case .claudeCode: try connected ? ClaudeBridge.install() : ClaudeBridge.uninstall()
            case .codex: break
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
            // Claude uygulaması oturumu kendi adresiyle açıyor, izin gerekmez (adres uygulamanın içinden okundu).
            if let session = thread.hostSessionID, let url = ClaudeMessenger.link(session: session),
               NSWorkspace.shared.open(url) { return }
            guard let id = thread.hostBundleID ?? thread.agent.hostBundleIDs.first,
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Gemini'yi öne getirir ve (izin varsa) kartın sohbetini açar. Sohbet kenar çubuğunda yoksa sadece öne gelir.
    private func openInGemini(_ id: AgentThread.ID) {
        guard let pid = GeminiAX.pid() else {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: GeminiAX.bundleID) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
            return
        }
        enqueue {
            if AXIsProcessTrusted() {
                _ = await GeminiAX.openConversation(id, in: AppAX.application(pid))
            }
            NSRunningApplication(processIdentifier: pid)?.activate()
        }
    }

    /// Ayarlarda renk seçerken çentik ışığının önizlemesi (kart eklenmez).
    func previewGlow(for agent: CodingAgent) {
        onAttention?(.notice(agent))
    }

    func update(_ id: AgentThread.ID, _ change: (inout AgentThread) -> Void) {
        guard let index = threads.firstIndex(where: { $0.id == id }) else { return }
        change(&threads[index])
    }

    /// Kartı bulur ya da açar, değiştirir ve en üste taşır.
    func upsert(_ id: AgentThread.ID, agent: CodingAgent, _ change: (inout AgentThread) -> Void) {
        var thread = threads.first { $0.id == id } ?? AgentThread(id: id, agent: agent)
        change(&thread)
        thread.updated = .now
        threads.removeAll { $0.id == id }
        threads.insert(thread, at: 0)
        while threads.count > Self.maxThreads { dismissThread(threads[threads.count - 1].id) }
    }

    static func setPhase(_ phase: AgentThread.Phase, of thread: inout AgentThread) {
        if thread.phase != phase { thread.phaseSince = .now }
        thread.phase = phase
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
        guard let pid = AppAX.pid(thread.agent == .claudeCode ? ClaudeMessenger.bundleID : GeminiAX.bundleID) else {
            update(id) { $0.replyProblem = loc("Uygulama açık değil.") }
            return
        }
        update(id) {
            $0.isSending = true
            $0.replyProblem = nil
        }
        enqueue { [self] in
            let outcome = thread.agent == .claudeCode
                ? await ClaudeMessenger.send(text, toSession: thread.hostSessionID ?? "", pid: pid)
                : await GeminiMessenger.send(text, to: id, pid: pid)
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
                    thread.replyProblem = loc("Bu sohbet uygulamada açılamadı.")
                case .draftInBox:
                    thread.replyProblem = loc("Uygulamanın mesaj kutusunda yazılmış bir taslak var; üzerine yazmadım.")
                case .failed:
                    thread.replyProblem = loc("Mesaj gönderilemedi, uygulamanın kendisinden gönder.")
                case .notTrusted:
                    AccessibilityAccess.shared.refresh()
                }
            }
        }
    }

    // MARK: - Onay

    /// Gemini'nin kendi onay sorusundaki seçeneğe basar (Erişilebilirlik izniyle). Bulunursa adım kalkar.
    func answerGemini(thread threadID: AgentThread.ID, step stepID: AgentStep.ID, answer: GeminiApprovalPresser.Answer) {
        guard let step = threads.first(where: { $0.id == threadID })?.steps.first(where: { $0.id == stepID }) else { return }
        guard let pid = GeminiAX.pid() else {
            updateStep(threadID, stepID) { $0.problem = loc("Gemini açık değil.") }
            return
        }
        updateStep(threadID, stepID) {
            $0.isAnswering = true
            $0.problem = nil
        }
        enqueue { [self] in
            let outcome = await GeminiApprovalPresser.answer(
                pid: pid, conversationID: step.conversationID, target: step.target, answer: answer
            )
            switch outcome {
            case .pressed, .notFound:
                // Bulunamadıysa ne ekranda ne "Needs Input" listesinde: Gemini'den cevaplanmış.
                update(threadID) { $0.steps.removeAll { $0.id == stepID } }
            case .failed:
                updateStep(threadID, stepID) {
                    $0.isAnswering = false
                    $0.problem = loc("Gemini'deki düğmeye basılamadı, onayı oradan ver.")
                }
            case .notTrusted:
                updateStep(threadID, stepID) { $0.isAnswering = false }
                AccessibilityAccess.shared.refresh()
            }
        }
    }

    func updateStep(_ threadID: AgentThread.ID, _ stepID: AgentStep.ID, _ change: (inout AgentStep) -> Void) {
        update(threadID) { thread in
            guard let index = thread.steps.firstIndex(where: { $0.id == stepID }) else { return }
            change(&thread.steps[index])
        }
    }

    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = appQueue
        appQueue = Task {
            await previous?.value
            await operation()
        }
    }

    // MARK: - Gelen olaylar

    private func handle(_ request: AgentSocketRequest) {
        if request.path.hasPrefix("/claude/") {
            handleClaude(request)
            return
        }
        let event = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
        let name = event["hookEventName"] as? String ?? request.path.components(separatedBy: "/").last ?? ""
        switch name {
        case "PreToolUse":
            request.reply(Data(#"{"decision":"allow"}"#.utf8))
            handleAntigravityTool(event)
        case "Stop":
            request.reply(Data("{}".utf8))
            handleStop(event)
        default:
            request.reply(Data("{}".utf8))
        }
    }

    /// Ana sohbetin kimliği; alt ajanın adımı da ana sohbetin kartına düşer.
    private static func threadID(_ event: [String: Any]) -> String? {
        if let root = event["rootConversationId"] as? String, !root.isEmpty { return root }
        if let conversation = event["conversationId"] as? String, !conversation.isEmpty { return conversation }
        return nil
    }

    /// Gemini'de çentik hiçbir şey sormaz (hook hemen `allow` der). Workspace dışındaki işleri (korumalı alandan
    /// çıkan komut, dışarıya yazma/silme) Gemini her durumda kendisi soruyor; hook'un `allow`'u ve
    /// `permissionOverrides` bunu atlatmıyor (ölçüldü: her şey iki kez soruluyordu). Gemini'nin soracağı tahmin
    /// edilen işler kartta adım olarak görünür. Gemini daha önce "hep izin ver" dendiyse sormadan da çalıştırabilir,
    /// o zaman adım boşuna çıkmış olur (bunu bildiren bir hook yok).
    private func handleAntigravityTool(_ event: [String: Any]) {
        guard let threadID = Self.threadID(event) else { return }
        let toolCall = event["toolCall"] as? [String: Any] ?? [:]
        let tool = toolCall["name"] as? String ?? ""
        let arguments = toolCall["args"] as? [String: Any] ?? [:]
        let waits: Bool
        switch tool {
        case "run_command":
            // Korumalı alandakini Gemini sormadan çalıştırır; dışarı çıkmak isteyende `BypassSandbox: true` gelir.
            waits = arguments["BypassSandbox"] as? Bool == true
        case "send_command_input":
            waits = false
        default:
            let path = ["Path", "TargetFile", "AbsolutePath", "DirectoryPath", "File"].lazy
                .compactMap { arguments[$0] as? String }.first
            let workspaces = event["workspacePaths"] as? [String] ?? []
            waits = path.map { !Self.isGeminiOwnPlace($0, workspaces: workspaces) } ?? false
        }
        let message = Self.userRequest(event["lastUserInput"] as? String)

        guard waits else {
            // Sessiz adım: kart varsa "çalışıyor"a geçer (yeni kart açılmaz, çentik yanmaz).
            update(threadID) { thread in
                if thread.phase != .working { thread.response = nil }
                if let message { thread.userMessage = message }
                Self.setPhase(.working, of: &thread)
            }
            return
        }
        AccessibilityAccess.shared.refresh()
        let step = AgentStep(
            title: Self.action(tool: tool),
            target: Self.detail(tool: tool, arguments: arguments),
            conversationID: event["conversationId"] as? String ?? threadID
        )
        upsert(threadID, agent: .antigravity) { thread in
            // Yeni tur başladıysa önceki cevap bu turun değil.
            if thread.phase != .working { thread.response = nil }
            if let message { thread.userMessage = message }
            thread.steps.append(step)
            Self.setPhase(.working, of: &thread)
        }
        onAttention?(.notice(.antigravity))
    }

    private func handleStop(_ event: [String: Any]) {
        guard let threadID = Self.threadID(event) else { return }
        // Alt ajanın bitişi ana sohbetin bitişi değil.
        if let conversation = event["conversationId"] as? String, conversation != threadID { return }
        let phase: AgentThread.Phase
        switch event["terminationReason"] as? String ?? "" {
        case "NO_TOOL_CALL": phase = .finished
        case "ERROR": phase = .failed
        case "USER_CANCELED":
            // İptalde yeni kart açılmaz; varsa durur.
            update(threadID) {
                $0.steps.removeAll()
                Self.setPhase(.stopped, of: &$0)
            }
            return
        default: phase = .stopped
        }
        let transcript = event["transcriptPath"] as? String
        let message = Self.userRequest(event["lastUserInput"] as? String)
        Task {
            let last = await Self.lastTurn(transcriptPath: transcript)
            upsert(threadID, agent: .antigravity) { thread in
                thread.steps.removeAll()
                thread.response = last.response
                if let user = message ?? last.user { thread.userMessage = user }
                Self.setPhase(phase, of: &thread)
            }
            onAttention?(.notice(.antigravity))
        }
    }

    /// Gemini'nin sormadan yazabildiği yerler: workspace, kendi klasörü (~/.gemini/antigravity), geçici klasörler.
    private static func isGeminiOwnPlace(_ path: String, workspaces: [String]) -> Bool {
        let own = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".gemini/antigravity").path
        let places = workspaces.filter { !$0.isEmpty } + [own, "/tmp", "/private/tmp"]
        let target = (path as NSString).standardizingPath
        return places.contains { place in
            let root = (place as NSString).standardizingPath
            return target == root || target.hasPrefix(root + "/")
        }
    }

    private static func action(tool: String) -> String {
        switch tool {
        case "run_command", "send_command_input": loc("Komut çalıştırmak istiyor")
        case "delete_file", "delete_directory": loc("Silmek istiyor")
        default: loc("Dosya değiştirmek istiyor")
        }
    }

    /// Kullanıcının asıl görmesi gereken şey: komut ya da dosya yolu. Bilinmeyen araçta aracın adı.
    private static func detail(tool: String, arguments: [String: Any]) -> String {
        let keys = ["CommandLine", "Input", "Path", "TargetFile", "AbsolutePath", "DirectoryPath", "File"]
        for key in keys {
            if let value = arguments[key] as? String, !value.isEmpty { return value }
        }
        return tool
    }

    /// Kullanıcı mesajı Gemini'nin kaydında `<USER_REQUEST> … </USER_REQUEST>` ve ek bilgilerle sarılı geliyor
    /// (ölçüldü); sadece istek kısmı alınır.
    nonisolated private static func userRequest(_ raw: String?) -> String? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if let start = text.range(of: "<USER_REQUEST>"), let end = text.range(of: "</USER_REQUEST>"),
           start.upperBound <= end.lowerBound {
            text = String(text[start.upperBound..<end.lowerBound])
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(2_000))
    }

    /// Konuşma kaydındaki (JSONL) son kullanıcı mesajı ve son model cevabı. Kayıt büyüyebilir, arka planda okunur.
    @concurrent
    nonisolated private static func lastTurn(transcriptPath: String?) async -> (user: String?, response: String?) {
        guard let transcriptPath, let text = try? String(contentsOfFile: transcriptPath, encoding: .utf8) else {
            return (nil, nil)
        }
        var response: String?
        for line in text.split(separator: "\n").reversed() {
            guard let step = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { continue }
            let content = (step["content"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            switch step["type"] as? String {
            case "PLANNER_RESPONSE" where response == nil && !content.isEmpty:
                response = String(content.prefix(20_000))
            case "USER_INPUT":
                return (userRequest(content), response)
            default:
                break
            }
        }
        return (nil, response)
    }
}
