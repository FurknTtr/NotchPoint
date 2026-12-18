//
//  AgentInbox.swift
//  NotchPoint
//

import Foundation

/// Panelin ajan yüzünden açılması gereken durumlar (`NotchWindowController` dinler).
enum AgentAttention {
    /// Onay bekleyen var: panel AI sekmesinde açılır, cevap verilene kadar açık kalır.
    case approval
    /// Onay bekleyen kalmadı.
    case settled
    /// Yeni bildirim (onay bekliyor, işini bitirdi…): çentik ajanın renginde kısa süre yanıp söner.
    case notice(CodingAgent)
}

struct PendingApproval: Identifiable {
    let id = UUID()
    let agent: CodingAgent
    /// "Komut çalıştırmak istiyor" gibi.
    let action: String
    /// Komutun kendisi ya da dosya yolu.
    let detail: String
    /// Ajanın kendi kısa açıklaması (İngilizce gelebilir).
    let summary: String?
    fileprivate let request: AgentSocketRequest
}

struct AgentNotice: Identifiable {
    let id = UUID()
    let agent: CodingAgent
    let title: String
    /// Ajanın son cevabı (bitiş bildiriminde; kartta kısaltılır, tıklayınca tamamı).
    var excerpt: String? = nil
    /// Gemini'de onay bekleyen komut. Doluysa kart "bekliyor" görünümündedir.
    var command: String? = nil
    var conversationID: String? = nil
    let date: Date = .now
    /// Çentikten Gemini'ye cevap verilirken.
    var isAnswering = false
    /// Gemini'deki soruya basılamadıysa / mesaj gönderilemediyse sebebi.
    var problem: String?
    /// "Yanıtla" açık mı ve yazılan mesaj (panel kapanıp açılınca kaybolmasın diye burada).
    var isReplying = false
    var replyDraft = ""
}

/// Ajanlardan gelen onay istekleri ve bildirimler. Köprü betikleri yerel soketten bağlanır.
@Observable
final class AgentInbox {
    static let shared = AgentInbox()

    private(set) var approvals: [PendingApproval] = []
    private(set) var notices: [AgentNotice] = []
    private(set) var isAntigravityConnected = false
    private(set) var connectionError: String?

    @ObservationIgnored var onAttention: ((AgentAttention) -> Void)?
    @ObservationIgnored private var server: AgentSocketServer?
    /// Gemini penceresinde aynı anda tek iş: iki oturuma art arda yanıt/onay verilirse biri öbürünün sohbet
    /// değiştirmesine ya da yazısına karışmasın diye sırayla çalışır.
    @ObservationIgnored private var geminiQueue: Task<Void, Never>?

    private func enqueueGemini(_ operation: @escaping @MainActor () async -> Void) {
        let previous = geminiQueue
        geminiQueue = Task {
            await previous?.value
            await operation()
        }
    }

    private static let maxNotices = 5

    private init() {}

    func start() {
        // Kartlardaki uygulama simgeleri için (LaunchServices, birkaç ms).
        AgentDetector.shared.refresh()
        AntigravityBridge.refreshScriptIfInstalled()
        refreshConnection()
        let server = AgentSocketServer { [weak self] request in self?.handle(request) }
        server.start()
        self.server = server
    }

    // MARK: - Bağlantı

    func refreshConnection() {
        isAntigravityConnected = AntigravityBridge.isInstalled
    }

    func setAntigravityConnected(_ connected: Bool) {
        do {
            if connected {
                try AntigravityBridge.install()
            } else {
                try AntigravityBridge.uninstall()
            }
            connectionError = nil
        } catch {
            connectionError = error.localizedDescription
        }
        refreshConnection()
    }

    // MARK: - Kullanıcının cevabı

    func decide(_ id: PendingApproval.ID, allow: Bool) {
        guard let index = approvals.firstIndex(where: { $0.id == id }) else { return }
        let approval = approvals.remove(at: index)
        approval.request.reply(Data(allow
            ? #"{"decision":"allow"}"#.utf8
            : #"{"decision":"deny","reason":"The user denied this in NotchPoint."}"#.utf8))
        if approvals.isEmpty { onAttention?(.settled) }
    }

    /// Ayarlarda renk seçerken çentik ışığının önizlemesi (bildirim eklenmez).
    func previewGlow(for agent: CodingAgent) {
        onAttention?(.notice(agent))
    }

    // MARK: - Yanıtla

    func setReplying(_ id: AgentNotice.ID, _ replying: Bool) {
        guard let index = notices.firstIndex(where: { $0.id == id }) else { return }
        notices[index].isReplying = replying
        notices[index].problem = nil
    }

    func setReplyDraft(_ id: AgentNotice.ID, _ text: String) {
        guard let index = notices.firstIndex(where: { $0.id == id }) else { return }
        notices[index].replyDraft = text
    }

    /// Yazılan mesajı o bildirimin Gemini sohbetine gönderir; giderse bildirim kalkar (ajan yeniden çalışır).
    func sendReply(_ id: AgentNotice.ID) {
        guard let index = notices.firstIndex(where: { $0.id == id }),
              let conversation = notices[index].conversationID else { return }
        let text = notices[index].replyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard let pid = GeminiAX.pid() else {
            notices[index].problem = loc("Gemini açık değil.")
            return
        }
        notices[index].isAnswering = true
        notices[index].problem = nil
        enqueueGemini { [self] in
            let outcome = await GeminiMessenger.send(text, to: conversation, pid: pid)
            guard let index = notices.firstIndex(where: { $0.id == id }) else { return }
            notices[index].isAnswering = false
            switch outcome {
            case .sent:
                notices.remove(at: index)
            case .conversationNotFound:
                notices[index].problem = loc("Bu sohbet Gemini'de bulunamadı.")
            case .draftInBox:
                notices[index].problem = loc("Gemini'nin mesaj kutusunda yazılmış bir taslak var; üzerine yazmadım.")
            case .failed:
                notices[index].problem = loc("Mesaj gönderilemedi, Gemini'den gönder.")
            case .notTrusted:
                AccessibilityAccess.shared.refresh()
            }
        }
    }

    func dismissNotice(_ id: AgentNotice.ID) {
        notices.removeAll { $0.id == id }
    }

    /// Gemini'nin kendi onay sorusundaki seçeneğe basar (Erişilebilirlik izniyle). Bulunursa bildirim kalkar.
    func answerGemini(_ id: AgentNotice.ID, answer: GeminiApprovalPresser.Answer) {
        guard let index = notices.firstIndex(where: { $0.id == id }), let target = notices[index].command else { return }
        guard let pid = GeminiAX.pid() else {
            notices[index].problem = loc("Gemini açık değil.")
            return
        }
        notices[index].isAnswering = true
        notices[index].problem = nil
        let conversation = notices[index].conversationID
        enqueueGemini { [self] in
            let outcome = await GeminiApprovalPresser.answer(
                pid: pid, conversationID: conversation, target: target, answer: answer
            )
            guard let index = notices.firstIndex(where: { $0.id == id }) else { return }
            notices[index].isAnswering = false
            switch outcome {
            case .pressed:
                notices.remove(at: index)
            case .notFound:
                // Ne ekranda ne "Needs Input" listesinde: Gemini'den cevaplanmış.
                notices.remove(at: index)
            case .failed:
                notices[index].problem = loc("Gemini'deki düğmeye basılamadı, onayı oradan ver.")
            case .notTrusted:
                AccessibilityAccess.shared.refresh()
            }
        }
    }

    // MARK: - Gelen olaylar

    private func handle(_ request: AgentSocketRequest) {
        let event = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
        let name = event["hookEventName"] as? String ?? request.path.components(separatedBy: "/").last ?? ""
        switch name {
        case "PreToolUse":
            handleAntigravityTool(event, request: request)
        case "Stop":
            request.reply(Data("{}".utf8))
            addStopNotice(event)
        default:
            request.reply(Data("{}".utf8))
        }
    }

    /// Gerçek onay kartı (cevap verilene kadar hook bekler). Gemini'de kullanılmıyor; Claude Code aşaması için duruyor.
    private func addApproval(_ event: [String: Any], request: AgentSocketRequest) {
        let toolCall = event["toolCall"] as? [String: Any] ?? [:]
        let tool = toolCall["name"] as? String ?? ""
        let arguments = toolCall["args"] as? [String: Any] ?? [:]
        let approval = PendingApproval(
            agent: .antigravity,
            action: Self.action(tool: tool),
            detail: Self.detail(tool: tool, arguments: arguments),
            summary: arguments["toolSummary"] as? String,
            request: request
        )
        let id = approval.id
        // Antigravity vazgeçerse (iptal, zaman aşımı) kart kalkar.
        request.onDisconnect = { [weak self] in
            guard let self else { return }
            self.approvals.removeAll { $0.id == id }
            if self.approvals.isEmpty { self.onAttention?(.settled) }
        }
        approvals.append(approval)
        onAttention?(.approval)
    }

    /// Gemini'de çentik hiçbir şey sormaz, sadece haber verir. Workspace dışındaki işleri (korumalı alandan çıkan
    /// komut, dışarıya yazma/silme) Gemini her durumda kendisi soruyor; hook'un `allow`'u ve `permissionOverrides`
    /// bunu atlatmıyor (ölçüldü: her şey iki kez soruluyordu). Bu yüzden hook hemen `allow` der; Gemini'nin
    /// soracağı tahmin edilen işler için bildirim çıkar. Gemini daha önce "hep izin ver" dendiyse sormadan da
    /// çalıştırabilir, o zaman bildirim boşuna çıkmış olur (bunu bildiren bir hook yok).
    private func handleAntigravityTool(_ event: [String: Any], request: AgentSocketRequest) {
        request.reply(Data(#"{"decision":"allow"}"#.utf8))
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
        guard waits else { return }
        let detail = Self.detail(tool: tool, arguments: arguments)
        AccessibilityAccess.shared.refresh()
        addNotice(AgentNotice(
            agent: .antigravity,
            title: Self.action(tool: tool),
            command: detail,
            conversationID: event["conversationId"] as? String
        ))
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

    private func addNotice(_ notice: AgentNotice) {
        notices.insert(notice, at: 0)
        if notices.count > Self.maxNotices { notices.removeLast(notices.count - Self.maxNotices) }
        onAttention?(.notice(notice.agent))
    }

    private func addStopNotice(_ event: [String: Any]) {
        // Konuşma durduysa Gemini'deki onay da artık beklemiyor.
        if let conversation = event["conversationId"] as? String {
            notices.removeAll { $0.command != nil && $0.conversationID == conversation }
        }
        // Alt ajanların bitişi bildirilmez, sadece ana konuşmanınki.
        if let root = event["rootConversationId"] as? String, !root.isEmpty,
           let conversation = event["conversationId"] as? String, conversation != root {
            return
        }
        let title: String
        switch event["terminationReason"] as? String ?? "" {
        case "USER_CANCELED": return
        case "NO_TOOL_CALL": title = loc("İşini bitirdi")
        case "ERROR": title = loc("Hata verdi")
        default: title = loc("Durdu")
        }
        let transcript = event["transcriptPath"] as? String
        Task {
            let excerpt = await Self.lastResponse(transcriptPath: transcript)
            addNotice(AgentNotice(
                agent: .antigravity,
                title: title,
                excerpt: excerpt,
                conversationID: event["conversationId"] as? String
            ))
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

    /// Konuşma kaydındaki (JSONL) son model cevabı. Kayıt büyüyebilir, arka planda okunur.
    @concurrent
    nonisolated private static func lastResponse(transcriptPath: String?) async -> String? {
        guard let transcriptPath, let text = try? String(contentsOfFile: transcriptPath, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n").reversed() {
            guard let step = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                  step["type"] as? String == "PLANNER_RESPONSE",
                  let content = step["content"] as? String else { continue }
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return String(trimmed.prefix(20_000)) }
        }
        return nil
    }
}
