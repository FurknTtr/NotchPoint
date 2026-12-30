//
//  AgentInbox+Gemini.swift
//  NotchPoint
//

import AppKit

/// Antigravity (Gemini uygulaması) olayları (`AntigravityBridge`). Hook sadece haber verir; onay ve soruların cevabı
/// Gemini'nin kendi penceresine basılarak verilir (Erişilebilirlik izni gerekir).
extension AgentInbox {
    func handleGemini(_ request: AgentSocketRequest) {
        let event = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
        let name = event["hookEventName"] as? String ?? request.path.components(separatedBy: "/").last ?? ""
        if let id = Self.threadID(event) { noteEvent(id) }
        switch name {
        case "PreToolUse":
            request.reply(Data(#"{"decision":"allow"}"#.utf8))
            handleGeminiTool(event)
        case "PostToolUse":
            request.reply(Data("{}".utf8))
            resolveGeminiStep(event)
        case "Stop":
            request.reply(Data("{}".utf8))
            handleGeminiStop(event)
        default:
            request.reply(Data("{}".utf8))
        }
    }

    /// Gemini'yi öne getirir ve (izin varsa) kartın sohbetini açar. Sohbet kenar çubuğunda yoksa sadece öne gelir.
    func openInGemini(_ id: AgentThread.ID) {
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
            case .windowHidden:
                updateStep(threadID, stepID) {
                    $0.isAnswering = false
                    $0.problem = loc("Pencere küçültülmüş ya da gizli.")
                }
            case .notTrusted:
                updateStep(threadID, stepID) { $0.isAnswering = false }
                AccessibilityAccess.shared.refresh()
            }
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
    private func handleGeminiTool(_ event: [String: Any]) {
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
        case "ask_question":
            waits = true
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
            conversationID: event["conversationId"] as? String ?? threadID,
            isCommand: tool == "run_command",
            questions: (arguments["questions"] as? [[String: Any]] ?? []).compactMap { AgentQuestion(gemini: $0) }
        )
        upsert(threadID, agent: .antigravity) { thread in
            // Yeni tur başladıysa önceki cevap bu turun değil.
            if thread.phase != .working { thread.response = nil }
            // Gemini'de reddedilen iş bize haber vermiyor (PostToolUse gelmez), adım "onay bekliyor" diye kalıyordu.
            // Yeni bir mesaj geldiyse önceki turun adımları bitmiştir; aynı iş yeniden sorulduysa eskisi atılır.
            if let message, message != thread.userMessage { Self.release(&thread.steps) }
            thread.steps.removeAll { $0.title == step.title && $0.target == step.target && $0.request == nil }
            if let message { thread.userMessage = message }
            thread.steps.append(step)
            Self.setPhase(.working, of: &thread)
        }
        onAttention?(.notice(.antigravity))
        Task {
            guard let text = await StepPreface.gemini(conversation: step.conversationID, tool: tool) else { return }
            updateStep(threadID, step.id) { $0.preface = text }
        }
    }

    /// İş çalıştıysa sorusu Gemini'nin kendi penceresinden cevaplanmıştır; adım karttan kalkar.
    private func resolveGeminiStep(_ event: [String: Any]) {
        guard let threadID = Self.threadID(event), let toolCall = event["toolCall"] as? [String: Any] else { return }
        let target = Self.detail(tool: toolCall["name"] as? String ?? "", arguments: toolCall["args"] as? [String: Any] ?? [:])
        update(threadID) { thread in
            guard let index = thread.steps.firstIndex(where: { $0.target == target }) else { return }
            thread.steps.remove(at: index)
        }
    }

    /// Kartta verilen cevapları Gemini'nin kendi soru kutusuna işaretleyip gönderir.
    func sendGeminiAnswers(thread threadID: AgentThread.ID, step: AgentStep) {
        guard let pid = GeminiAX.pid() else {
            updateStep(threadID, step.id) { $0.problem = loc("Gemini açık değil.") }
            return
        }
        let replies = step.questions.enumerated().map { index, question in
            GeminiQuestionPresser.Reply(
                question: question.text,
                labels: (step.picks[index] ?? []).sorted().map { question.options[$0].label },
                typed: (step.typed[index] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        updateStep(threadID, step.id) {
            $0.isAnswering = true
            $0.problem = nil
        }
        enqueue { [self] in
            let outcome = await GeminiQuestionPresser.answer(pid: pid, conversationID: step.conversationID, replies: replies)
            switch outcome {
            case .pressed, .notFound:
                update(threadID) { $0.steps.removeAll { $0.id == step.id } }
            case .failed:
                updateStep(threadID, step.id) {
                    $0.isAnswering = false
                    $0.problem = loc("Gemini'de cevaplanamadı, cevabı oradan ver.")
                }
            case .windowHidden:
                updateStep(threadID, step.id) {
                    $0.isAnswering = false
                    $0.problem = loc("Pencere küçültülmüş ya da gizli.")
                }
            case .notTrusted:
                updateStep(threadID, step.id) { $0.isAnswering = false }
                AccessibilityAccess.shared.refresh()
            }
        }
    }

    private func handleGeminiStop(_ event: [String: Any]) {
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
        case "ask_question": loc("Sana bir soru soruyor")
        default: loc("Dosya değiştirmek istiyor")
        }
    }

    /// Kullanıcının asıl görmesi gereken şey: komut ya da dosya yolu. Bilinmeyen araçta aracın adı.
    private static func detail(tool: String, arguments: [String: Any]) -> String {
        if let questions = arguments["questions"] as? [[String: Any]] {
            return questions.compactMap { $0["question"] as? String }.joined(separator: "\n")
        }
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
