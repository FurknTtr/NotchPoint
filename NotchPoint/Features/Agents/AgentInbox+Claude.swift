//
//  AgentInbox+Claude.swift
//  NotchPoint
//

import AppKit

/// Claude Code olayları (`ClaudeBridge`). Hepsi hook ile gelir, hiçbir macOS izni gerekmez. Gemini'den farkı: onayı
/// hook gerçekten verebiliyor, çentikteki düğme kararın kendisi.
extension AgentInbox {
    /// Oturumun açık olduğu yer (köprü betiği ortam değişkenlerinden ekler).
    private struct Host {
        let bundleID: String?
        let sessionID: String?

        func apply(to thread: inout AgentThread) {
            thread.hostBundleID = bundleID ?? thread.hostBundleID
            thread.hostSessionID = sessionID ?? thread.hostSessionID
        }
    }

    func handleClaude(_ request: AgentSocketRequest) {
        let event = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
        let address = URLComponents(string: request.path)
        func parameter(_ name: String) -> String? {
            address?.queryItems?.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
        let host = Host(bundleID: parameter("app"), sessionID: parameter("session"))
        guard let session = event["session_id"] as? String, !session.isEmpty else {
            request.reply(Data())
            return
        }
        let name = address?.path.components(separatedBy: "/").last ?? ""
        if name == "PermissionRequest" {
            addClaudeStep(event, session: session, host: host, request: request)
            return
        }
        // Boş cevap "karar yok" demek (UserPromptSubmit'te yazılan her şey Claude'un bağlamına girerdi).
        request.reply(Data())

        switch name {
        case "UserPromptSubmit":
            guard let message = Self.claudePrompt(event["prompt"] as? String) else { return }
            upsert(session, agent: .claudeCode) { thread in
                Self.release(&thread.steps)
                host.apply(to: &thread)
                thread.userMessage = message
                thread.response = nil
                thread.closingQuestion = nil
                Self.setPhase(.working, of: &thread)
            }
            watchClaude(session, event: event, restart: true)
        case "PostToolUse" where event["tool_name"] as? String == "mcp__ccd_turn__wrap_up":
            let question = Self.closingQuestion(event["tool_input"] as? [String: Any] ?? [:])
            upsert(session, agent: .claudeCode) { $0.closingQuestion = question }
        case "PostToolUse":
            // İş çalıştıysa sorusu cevaplanmıştır (Claude'un kendi penceresinden de olabilir).
            let target = Self.claudeTarget(tool: event["tool_name"] as? String ?? "",
                                           input: event["tool_input"] as? [String: Any] ?? [:])
            update(session) { thread in
                guard let index = thread.steps.firstIndex(where: { $0.target == target }) else { return }
                thread.steps.remove(at: index).request?.reply(Data())
            }
        case "Stop":
            AccessibilityAccess.shared.refresh()
            let response = (event["last_assistant_message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            upsert(session, agent: .claudeCode) { thread in
                Self.release(&thread.steps)
                host.apply(to: &thread)
                thread.response = response.isEmpty ? nil : String(response.prefix(20_000))
                Self.setPhase(.finished, of: &thread)
                thread.watch = nil
            }
            onAttention?(.notice(.claudeCode))
        case "SessionEnd":
            update(session) { thread in
                Self.release(&thread.steps)
                if thread.phase == .working { Self.setPhase(.stopped, of: &thread) }
                thread.watch = nil
            }
        default:
            break
        }
    }

    private func addClaudeStep(_ event: [String: Any], session: String, host: Host, request: AgentSocketRequest) {
        let tool = event["tool_name"] as? String ?? ""
        let input = event["tool_input"] as? [String: Any] ?? [:]
        let questions = tool == "AskUserQuestion"
            ? (input["questions"] as? [[String: Any]] ?? []).compactMap { AgentQuestion($0) } : []
        let isPlan = tool == "ExitPlanMode"
        // Çentikten cevaplanmayanlar: hook hemen bırakılır, kart sadece haber verir.
        let needsClaude = isPlan
            || (tool == "AskUserQuestion" && (questions.isEmpty || questions.contains { $0.options.isEmpty }))
        if needsClaude { request.reply(Data()) }
        let step = AgentStep(
            title: Self.claudeAction(tool: tool),
            target: Self.claudeTarget(tool: tool, input: input),
            conversationID: session,
            request: needsClaude ? nil : request,
            isPlan: isPlan,
            questions: needsClaude ? [] : questions,
            input: questions.isEmpty ? [:] : input
        )
        let id = step.id
        // Claude vazgeçerse (oturum kapandı, zaman aşımı) adım kalkar.
        request.onDisconnect = { [weak self] in
            self?.update(session) { $0.steps.removeAll { $0.id == id } }
        }
        upsert(session, agent: .claudeCode) { thread in
            if thread.phase != .working { thread.response = nil }
            host.apply(to: &thread)
            thread.steps.append(step)
            Self.setPhase(.working, of: &thread)
        }
        watchClaude(session, event: event)
        onAttention?(.notice(.claudeCode))
    }

    /// Tur sürerken kaydı izler: Claude'un kendi penceresinden cevaplanan iş karttan kalkar, kesilen tur "Durdu" olur.
    /// `restart`: yeni mesaj yeni tur demek, öncekinin kesilmesi artık sayılmaz.
    private func watchClaude(_ session: String, event: [String: Any], restart: Bool = false) {
        guard let path = event["transcript_path"] as? String else { return }
        update(session) { thread in
            guard restart || thread.watch == nil else { return }
            let start = Date.now
            thread.watch = ThreadWatch(Task { [weak self] in
                await ClaudeTranscript.follow(path: path, since: start) { self?.handleTranscript($0, session: session) }
            })
        }
    }

    private func handleTranscript(_ event: ClaudeTranscript.Event, session: String) {
        update(session) { thread in
            switch event {
            case .answered(let target, let time):
                // Aynı iş arka arkaya istenebilir; sonuç, istekten sonraysa onundur.
                guard let index = thread.steps.firstIndex(where: { $0.target == target && $0.date < time }) else { return }
                thread.steps.remove(at: index).request?.reply(Data())
            case .interrupted:
                Self.release(&thread.steps)
                Self.setPhase(.stopped, of: &thread)
                thread.watch = nil
            }
        }
    }

    /// Çentikteki İzin ver / Reddet: hook'a kararı yazar, Claude beklemeden devam eder.
    func answerClaude(thread threadID: AgentThread.ID, step stepID: AgentStep.ID, allow: Bool) {
        decideClaude(threadID, stepID, allow
            ? ["behavior": "allow"]
            : ["behavior": "deny", "message": "The user denied this in NotchPoint."])
    }

    func pickClaudeOption(thread threadID: AgentThread.ID, step stepID: AgentStep.ID, question: Int, option: Int) {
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

    func showClaudeQuestion(thread threadID: AgentThread.ID, step stepID: AgentStep.ID, page: Int) {
        updateStep(threadID, stepID) { step in
            if step.questions.indices.contains(page) { step.page = page }
        }
    }

    func typeClaudeAnswer(thread threadID: AgentThread.ID, step stepID: AgentStep.ID, question: Int, text: String) {
        updateStep(threadID, stepID) { step in
            step.typed[question] = text
            // Tek seçimlik soruda kendi cevabın seçeneğin yerine geçer.
            if !text.isEmpty, !step.questions[question].allowsMultiple { step.picks[question] = nil }
        }
    }

    /// Sorunun cevabı, aracın girdisine `answers` (soru yazısı → seçenek ya da kendi yazdığın) eklenerek verilir;
    /// Claude uygulamasının kendi penceresi de kayda aynı biçimde yazıyor (ölçüldü).
    func sendClaudeAnswers(thread threadID: AgentThread.ID, step stepID: AgentStep.ID) {
        guard let step = threads.first(where: { $0.id == threadID })?.steps.first(where: { $0.id == stepID }) else { return }
        var answers: [String: String] = [:]
        for (index, question) in step.questions.enumerated() {
            answers[question.text] = step.answer(to: index)
        }
        guard !answers.values.contains("") else { return }
        var input = step.input
        input["answers"] = answers
        decideClaude(threadID, stepID, ["behavior": "allow", "updatedInput": input])
    }

    private func decideClaude(_ threadID: AgentThread.ID, _ stepID: AgentStep.ID, _ decision: [String: Any]) {
        update(threadID) { thread in
            guard let index = thread.steps.firstIndex(where: { $0.id == stepID }) else { return }
            let answer = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
            let data = (try? JSONSerialization.data(withJSONObject: answer)) ?? Data()
            thread.steps.remove(at: index).request?.reply(data)
        }
    }

    // MARK: - Olaydan yazıya

    private static func claudeAction(tool: String) -> String {
        switch tool {
        case "Bash": loc("Komut çalıştırmak istiyor")
        case "Write", "Edit", "MultiEdit", "NotebookEdit": loc("Dosya değiştirmek istiyor")
        case "Read", "Glob", "Grep": loc("Dosya okumak istiyor")
        case "WebFetch", "WebSearch": loc("İnternete erişmek istiyor")
        case "AskUserQuestion": loc("Sana bir soru soruyor")
        case "ExitPlanMode": loc("Planını onaylamanı istiyor")
        default: loc("\(tool) aracını kullanmak istiyor")
        }
    }

    /// Neyin onaylandığı: komut, dosya yolu, adres… Tanınmayan araçta (ör. MCP) girdinin tamamı görünür; karar
    /// gerçekten buradan verildiği için hiçbir şey gizlenmez.
    nonisolated static func claudeTarget(tool: String, input: [String: Any]) -> String {
        let key: String? = switch tool {
        case "Bash": "command"
        case "Write", "Edit", "MultiEdit", "Read": "file_path"
        case "NotebookEdit": "notebook_path"
        case "Glob", "Grep": "pattern"
        case "WebFetch": "url"
        case "WebSearch": "query"
        default: nil
        }
        // Plan metni karşılaştırılmaz: kayda geçen hook'a gelenden farklı olabiliyor (ölçüldü), aynı anda tek plan bekler.
        if tool == "ExitPlanMode" { return tool }
        if let key, let value = input[key] as? String, !value.isEmpty { return value }
        if tool == "AskUserQuestion", let questions = input["questions"] as? [[String: Any]] {
            return questions.compactMap { $0["question"] as? String }.joined(separator: "\n")
        }
        guard !input.isEmpty, let data = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys, .withoutEscapingSlashes])
        else { return tool }
        return String(decoding: data, as: UTF8.self)
    }

    /// Claude uygulamasının tur sonu kutusu. Düğmeler ya hazır yazı (`label`) ya da uygulamanın kendi işi (`action`).
    private static func closingQuestion(_ input: [String: Any]) -> ClosingQuestion? {
        guard let text = input["ask"] as? String, !text.isEmpty else { return nil }
        let choices = (input["actions"] as? [[String: Any]] ?? []).compactMap { choice -> String? in
            switch choice["action"] as? String {
            case "commit": "Commit"
            case "create_pr": loc("PR aç")
            case "merge": loc("Birleştir")
            default: choice["label"] as? String
            }
        }
        return ClosingQuestion(text: text, choices: choices)
    }

    /// Yazdığın mesaj. Claude uygulaması bazen araya kendi notlarını koyuyor (`<system-reminder>…`); onlar atılır,
    /// geriye bir şey kalmazsa (arka plan işi haberi gibi) bu senin mesajın değildir.
    private static func claudePrompt(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let text = raw
            .replacingOccurrences(of: "<system-reminder[^>]*>[\\s\\S]*?</system-reminder[^>]*>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty || text.hasPrefix("<task-notification") { return nil }
        return String(text.prefix(2_000))
    }
}
