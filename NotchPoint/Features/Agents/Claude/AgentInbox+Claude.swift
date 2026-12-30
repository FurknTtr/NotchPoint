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
        let transcriptPath: String?
        /// Claude Code'un kendi oturum kimliği.
        let session: String?

        func apply(to thread: inout AgentThread) {
            thread.liveSession = session ?? thread.liveSession
            thread.hostBundleID = bundleID ?? thread.hostBundleID
            thread.hostSessionID = sessionID ?? thread.hostSessionID
            thread.transcriptPath = transcriptPath ?? thread.transcriptPath
        }
    }

    func handleClaude(_ request: AgentSocketRequest) {
        let event = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
        let address = URLComponents(string: request.path)
        func parameter(_ name: String) -> String? {
            address?.queryItems?.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
        let host = Host(bundleID: parameter("app"), sessionID: parameter("session"),
                        transcriptPath: event["transcript_path"] as? String,
                        session: event["session_id"] as? String)
        guard let session = event["session_id"] as? String, !session.isEmpty else {
            request.reply(Data())
            return
        }
        let name = address?.path.components(separatedBy: "/").last ?? ""
        noteEvent(session)
        if name == "PermissionRequest" {
            addClaudeStep(event, session: session, host: host, request: request)
            return
        }
        // Boş cevap "karar yok" demek (UserPromptSubmit'te yazılan her şey Claude'un bağlamına girerdi).
        request.reply(Data())

        switch name {
        case "UserPromptSubmit":
            guard let message = Self.claudePrompt(event["prompt"] as? String) else { return }
            // Senden bir şey yoksa olmayan kart açılmaz, varsa çalışmaya geçer.
            guard message.text != nil || threads.contains(where: { $0.id == cardID(session) }) else { return }
            upsert(session, agent: .claudeCode) { thread in
                Self.releaseMainSteps(of: &thread)
                host.apply(to: &thread)
                if let text = message.text {
                    thread.userMessage = text
                    thread.messageSender = message.sender
                    thread.spawnTask = message.spawnTask
                }
                thread.response = nil
                thread.recap = nil
                thread.nextRecap = nil
                thread.closingQuestion = nil
                Self.setPhase(.working, of: &thread)
            }
            watchClaude(session, event: event, restart: true)
        case "PostToolUse" where event["tool_name"] as? String == "mcp__ccd_turn__wrap_up":
            let input = event["tool_input"] as? [String: Any] ?? [:]
            let question = Self.closingQuestion(input)
            let recap = (input["recap"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            upsert(session, agent: .claudeCode) { thread in
                host.apply(to: &thread)
                thread.closingQuestion = question
                thread.nextRecap = recap.isEmpty ? nil : recap
            }
        case "PostToolUse":
            // İş çalıştıysa sorusu cevaplanmıştır (Claude'un kendi penceresinden de olabilir).
            let target = Self.claudeTarget(tool: event["tool_name"] as? String ?? "",
                                           input: event["tool_input"] as? [String: Any] ?? [:])
            let agentID = event["agent_id"] as? String
            update(session) { thread in
                guard let index = thread.steps.firstIndex(where: { $0.target == target && $0.agentID == agentID }) else { return }
                thread.steps.remove(at: index).request?.reply(Data())
            }
        case "Stop":
            AccessibilityAccess.shared.refresh()
            let response = (event["last_assistant_message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            upsert(session, agent: .claudeCode) { thread in
                Self.releaseMainSteps(of: &thread)
                host.apply(to: &thread)
                thread.response = response.isEmpty ? nil : String(response.prefix(20_000))
                thread.recap = thread.nextRecap
                thread.nextRecap = nil
                Self.setPhase(.finished, of: &thread)
                thread.watch = nil
            }
            onAttention?(.notice(.claudeCode))
        case "SessionEnd":
            update(session) { thread in
                // Bırakılan eski kimliğin kapanışı, yenisiyle süren sohbeti durdurmaz.
                guard thread.liveSession ?? session == session else { return }
                Self.release(&thread.steps)
                if thread.phase == .working { Self.setPhase(.stopped, of: &thread) }
                thread.watch = nil
            }
        default:
            break
        }
    }

    /// Ana turun bekleyen işlerini bırakır. Arka plandaki alt ajanınki kalır: tur onu beklemeden bitebiliyor.
    private static func releaseMainSteps(of thread: inout AgentThread) {
        var own = thread.steps.filter { $0.agentID == nil }
        thread.steps.removeAll { $0.agentID == nil }
        release(&own)
    }

    private func addClaudeStep(_ event: [String: Any], session: String, host: Host, request: AgentSocketRequest) {
        let tool = event["tool_name"] as? String ?? ""
        let input = event["tool_input"] as? [String: Any] ?? [:]
        let questions = tool == "AskUserQuestion"
            ? (input["questions"] as? [[String: Any]] ?? []).compactMap { AgentQuestion(claude: $0) } : []
        let isPlan = tool == "ExitPlanMode"
        // Çentikten cevaplanmayanlar: hook hemen bırakılır, kart sadece haber verir.
        let needsClaude = isPlan
            || (tool == "AskUserQuestion" && (questions.isEmpty || questions.contains { $0.options.isEmpty }))
        if needsClaude { request.reply(Data()) }
        let agentID = event["agent_id"] as? String
        var step = AgentStep(
            title: Self.claudeAction(tool: tool),
            target: Self.claudeTarget(tool: tool, input: input),
            conversationID: session,
            isCommand: tool == "Bash",
            agentID: agentID,
            // `agent_type` ana oturumda da gelebiliyor (`--agent` ile açılmışsa); yardımcı ancak kimliği varsa.
            agentName: agentID == nil ? nil : event["agent_type"] as? String,
            request: needsClaude ? nil : request,
            isPlan: isPlan,
            tool: Self.isKnownClaudeTool(tool) ? nil : ToolSummary(tool: tool, input: input),
            questions: needsClaude ? [] : questions,
            input: questions.isEmpty ? [:] : input
        )
        let id = step.id
        // Claude vazgeçerse (oturum kapandı, zaman aşımı) adım kalkar.
        request.onDisconnect = { [weak self] in
            self?.update(session) { $0.steps.removeAll { $0.id == id } }
        }
        if let agentID { step.watch = watchSubagent(agentID, step: id, target: step.target, session: session, event: event) }
        upsert(session, agent: .claudeCode) { [step] thread in
            host.apply(to: &thread)
            thread.steps.append(step)
            // Ana tur bitmişken isteyen arka plandaki alt ajandır; ana cevap ve durum yerinde kalır.
            if agentID != nil, thread.phase != .working { return }
            if thread.phase != .working { thread.response = nil }
            Self.setPhase(.working, of: &thread)
        }
        if agentID == nil { watchClaude(session, event: event) }
        if let path = event["transcript_path"] as? String {
            let path = agentID.map { Self.subagentTranscript($0, of: path) } ?? path
            Task { [target = step.target] in
                guard let text = await StepPreface.claude(path: path, target: target) else { return }
                updateStep(session, id) { $0.preface = text }
            }
        }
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

    /// Alt ajanın konuşması ayrı dosyada: `<oturum>/subagents/agent-<kimlik>.jsonl`.
    private static func subagentTranscript(_ agentID: String, of path: String) -> String {
        (path as NSString).deletingPathExtension + "/subagents/agent-\(agentID).jsonl"
    }

    /// Alt ajanın isteği Claude'un penceresinden cevaplanırsa adım kalkar.
    private func watchSubagent(_ agentID: String, step: AgentStep.ID, target: String, session: String, event: [String: Any]) -> ThreadWatch? {
        guard let path = event["transcript_path"] as? String else { return nil }
        let start = Date.now
        return ThreadWatch(Task { [weak self] in
            await ClaudeTranscript.follow(path: Self.subagentTranscript(agentID, of: path), since: start) { event in
                guard case .answered(target, _) = event else { return }
                self?.update(session) { thread in
                    guard let index = thread.steps.firstIndex(where: { $0.id == step }) else { return }
                    thread.steps.remove(at: index).request?.reply(Data())
                }
            }
        })
    }

    private func handleTranscript(_ event: ClaudeTranscript.Event, session: String) {
        update(session) { thread in
            switch event {
            case .answered(let target, let time):
                // Aynı iş arka arkaya istenebilir; sonuç, istekten sonraysa onundur.
                guard let index = thread.steps.firstIndex(where: { $0.target == target && $0.agentID == nil && $0.date < time }) else { return }
                thread.steps.remove(at: index).request?.reply(Data())
            case .interrupted:
                Self.release(&thread.steps)
                Self.setPhase(.stopped, of: &thread)
                thread.watch = nil
            }
        }
    }

    /// Sorunun cevabı, aracın girdisine `answers` (soru yazısı → seçenek ya da kendi yazdığın) eklenerek verilir;
    /// Claude uygulamasının kendi penceresi de kayda aynı biçimde yazıyor (ölçüldü).
    func sendClaudeAnswers(thread threadID: AgentThread.ID, step: AgentStep) {
        var answers: [String: String] = [:]
        for (index, question) in step.questions.enumerated() { answers[question.text] = step.answer(to: index) }
        var input = step.input
        input["answers"] = answers
        decideHook(threadID, step.id, ["behavior": "allow", "updatedInput": input])
    }

    // MARK: - Olaydan yazıya

    private static func isKnownClaudeTool(_ tool: String) -> Bool {
        ["Bash", "Write", "Edit", "MultiEdit", "NotebookEdit", "Read", "Glob", "Grep", "WebFetch", "WebSearch", "AskUserQuestion",
         "ExitPlanMode"].contains(tool)
    }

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
    /// geriye bir şey kalmazsa (arka plan işi haberi gibi) bu senin mesajın değildir. Uygulamanın yan oturum haberi
    /// (`<side-sessions-event>…`) de atılır ama yeni bir tur başlatır: tek başına gelirse `text` `nil`, önceki mesajın kalır.
    private static func claudePrompt(_ raw: String?) -> (text: String?, sender: String?, spawnTask: String?)? {
        guard let raw else { return nil }
        let withoutEvent = raw.removingTag("side-sessions-event")
        let text = withoutEvent.removingTag("system-reminder").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty || text.hasPrefix("<task-notification") { return withoutEvent == raw ? nil : (nil, nil, nil) }
        if let message = PeerMessage(text) { return (String(message.text.prefix(2_000)), message.sender, nil) }
        // Kalıp kesilmemiş metinde aranır, açıklama bölümü uzun olabiliyor.
        return (String(text.prefix(2_000)), nil, SpawnTask.text(in: text).map { String($0.prefix(2_000)) })
    }
}

private extension String {
    /// Kapanan etiketi içindekiyle birlikte atar; yazıda sadece adı geçen etikete dokunmaz.
    func removingTag(_ name: String) -> String {
        replacingOccurrences(of: "<\(name)[^>]*>[\\s\\S]*?</\(name)[^>]*>", with: "", options: .regularExpression)
    }
}
