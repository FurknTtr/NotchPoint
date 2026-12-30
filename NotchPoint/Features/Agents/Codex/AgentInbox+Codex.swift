//
//  AgentInbox+Codex.swift
//  NotchPoint
//

import Foundation

/// Codex olayları (`CodexBridge`). Hepsi hook ile gelir, hiçbir macOS izni gerekmez.
extension AgentInbox {
    /// ChatGPT uygulamasındaki sohbeti açan adres (resmî: `codex://threads/<kimlik>`).
    nonisolated static func codexLink(session: String) -> URL? {
        URL(string: "codex://threads/" + session)
    }

    func handleCodex(_ request: AgentSocketRequest) {
        let event = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
        let name = request.path.components(separatedBy: "/").last ?? ""
        guard let session = event["session_id"] as? String, !session.isEmpty else {
            request.reply(Data())
            return
        }
        // Hook'lar çalıştığına göre kullanıcı onları Codex'te onaylamış.
        if !AppSettings.shared.codexHooksConfirmed { AppSettings.shared.codexHooksConfirmed = true }

        // Panel ajanlar için: ChatGPT'nin düz sohbeti kart açmaz, çentiği yakmaz.
        if CodexTranscript.isPlainChat(path: event["transcript_path"] as? String) {
            request.reply(Data())
            return
        }

        noteEvent(session)
        if name == "PermissionRequest" {
            addCodexStep(event, session: session, request: request)
            return
        }
        // Boş cevap "karar yok" demek.
        request.reply(Data())

        switch name {
        case "UserPromptSubmit":
            let message = (event["prompt"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !message.isEmpty else { return }
            upsert(session, agent: .codex) { thread in
                Self.release(&thread.steps)
                // Codex hook'a hangi uygulamada çalıştığını söylemiyor (ölçüldü); oturum kimliği sohbetin kimliği.
                thread.hostSessionID = session
                thread.transcriptPath = event["transcript_path"] as? String ?? thread.transcriptPath
                thread.userMessage = String(message.prefix(2_000))
                thread.response = nil
                thread.closingQuestion = nil
                Self.setPhase(.working, of: &thread)
            }
        case "Stop":
            let response = (event["last_assistant_message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            upsert(session, agent: .codex) { thread in
                Self.release(&thread.steps)
                thread.hostSessionID = session
                thread.transcriptPath = event["transcript_path"] as? String ?? thread.transcriptPath
                thread.response = response.isEmpty ? nil : String(response.prefix(20_000))
                Self.setPhase(.finished, of: &thread)
            }
            onAttention?(.notice(.codex))
        case "PreToolUse":
            addCodexWindowStep(event, session: session)
        case "PostToolUse":
            // İş çalıştıysa izni verilmiştir (Codex'in kendi penceresinden de olabilir).
            let target = Self.codexTarget(event)
            update(session) { thread in
                guard let index = thread.steps.firstIndex(where: { $0.target == target }) else { return }
                thread.steps.remove(at: index).request?.reply(Data())
            }
        case "Interrupt":
            update(session) { thread in
                Self.release(&thread.steps)
                Self.setPhase(.stopped, of: &thread)
            }
        case "SessionEnd":
            update(session) { thread in
                Self.release(&thread.steps)
                if thread.phase == .working { Self.setPhase(.stopped, of: &thread) }
            }
        default:
            break
        }
    }

    /// Çentikte en uzun bekleme. Codex bu sırada kendi sorusunu göstermiyor; süre dolunca karar ona bırakılır.
    private static let codexApprovalWait: Duration = .seconds(60)

    private func addCodexStep(_ event: [String: Any], session: String, request: AgentSocketRequest) {
        let tool = event["tool_name"] as? String ?? ""
        let step = AgentStep(title: Self.codexAction(tool), target: Self.codexTarget(event), conversationID: session,
                             isCommand: tool == "Bash",
                             agentName: event["agent_id"] == nil ? nil : event["agent_type"] as? String, request: request,
                             tool: ["Bash", "apply_patch"].contains(tool)
                                 ? nil : ToolSummary(tool: tool, input: event["tool_input"] as? [String: Any] ?? [:]))
        let id = step.id
        var isCancelled = false
        // Codex vazgeçerse (tur kesildi) adım kalkar.
        request.onDisconnect = { [weak self] in
            isCancelled = true
            self?.update(session) { $0.steps.removeAll { $0.id == id } }
        }
        let transcript = event["transcript_path"] as? String
        Task {
            // Codex izinleri kendisi inceliyorsa karışılmaz, boşuna sorulmasın.
            if await CodexTranscript.reviewsAutomatically(path: transcript) {
                request.reply(Data())
                return
            }
            guard !isCancelled else { return }
            upsert(session, agent: .codex) { thread in
                if thread.phase != .working { thread.response = nil }
                thread.hostSessionID = session
                thread.transcriptPath = event["transcript_path"] as? String ?? thread.transcriptPath
                thread.steps.append(step)
                Self.setPhase(.working, of: &thread)
            }
            onAttention?(.notice(.codex))
            try? await Task.sleep(for: Self.codexApprovalWait)
            leaveToCodex(thread: session, step: id)
        }
    }

    /// Codex'in kendi aracıyla sorduğu ek izin ya da soru. Hook karar veremez; izin, ChatGPT penceresindeki düğmeye
    /// basılarak verilir (Erişilebilirlik), soru sadece haber verilir. Cevaplanınca `PostToolUse` gelir, adım kalkar.
    private func addCodexWindowStep(_ event: [String: Any], session: String) {
        let tool = event["tool_name"] as? String ?? ""
        if tool == "request_user_input_async" {
            // Codex'i bekletmiyor: tur biter, cevap yeni mesaj olarak gider (ölçüldü). Claude'un tur sonu sorusu gibi.
            let question = Self.codexClosingQuestion(event["tool_input"] as? [String: Any] ?? [:])
            upsert(session, agent: .codex) { $0.closingQuestion = question }
            return
        }
        guard tool == "request_permissions" || tool == "request_user_input" else { return }
        let input = event["tool_input"] as? [String: Any] ?? [:]
        var step = AgentStep(title: Self.codexAction(tool), target: Self.codexTarget(event), conversationID: session)
        if tool == "request_permissions" { step.windowPromptReason = input["reason"] as? String ?? "" }
        let transcript = event["transcript_path"] as? String
        Task { [step] in
            if tool == "request_permissions", await CodexTranscript.reviewsAutomatically(path: transcript) { return }
            AccessibilityAccess.shared.refresh()
            upsert(session, agent: .codex) { thread in
                if thread.phase != .working { thread.response = nil }
                thread.hostSessionID = session
                thread.transcriptPath = event["transcript_path"] as? String ?? thread.transcriptPath
                thread.steps.append(step)
                Self.setPhase(.working, of: &thread)
            }
            onAttention?(.notice(.codex))
        }
    }

    /// Çentikteki İzin ver / Reddet: ChatGPT'deki sorunun düğmesine basar.
    func answerCodexPrompt(thread threadID: AgentThread.ID, step stepID: AgentStep.ID, allow: Bool) {
        guard let step = threads.first(where: { $0.id == threadID })?.steps.first(where: { $0.id == stepID }) else { return }
        guard let pid = AppAX.pid(CodexMessenger.bundleID) else {
            updateStep(threadID, stepID) { $0.problem = loc("Uygulama açık değil.") }
            return
        }
        updateStep(threadID, stepID) {
            $0.isAnswering = true
            $0.problem = nil
        }
        enqueue { [self] in
            let outcome = await CodexMessenger.answerPrompt(allow: allow, reason: step.windowPromptReason ?? "",
                                                            session: threadID, pid: pid)
            if case .sent = outcome {
                update(threadID) { $0.steps.removeAll { $0.id == stepID } }
                return
            }
            if case .notTrusted = outcome { AccessibilityAccess.shared.refresh() }
            updateStep(threadID, stepID) {
                $0.isAnswering = false
                $0.problem = if case .windowHidden = outcome {
                    loc("Pencere küçültülmüş ya da gizli.")
                } else {
                    loc("Codex'teki düğmeye basılamadı, cevabını oradan ver.")
                }
            }
        }
    }

    /// Kararı Codex'in kendi penceresine bırakır; adım, cevaplanana kadar hatırlatma olarak kartta kalır.
    func leaveToCodex(thread threadID: AgentThread.ID, step stepID: AgentStep.ID) {
        updateStep(threadID, stepID) { step in
            step.request?.reply(Data())
            step.request = nil
        }
    }

    /// Birden çok soruda seçenek gösterilmez (hangisine cevap verildiği belli olmazdı), yanıt kutusundan yazılır.
    private static func codexClosingQuestion(_ input: [String: Any]) -> ClosingQuestion? {
        let questions = input["questions"] as? [[String: Any]] ?? []
        let texts = questions.compactMap { $0["question"] as? String ?? $0["title"] as? String }
        guard !texts.isEmpty else { return nil }
        let options = questions.count == 1 ? questions[0]["options"] as? [Any] ?? [] : []
        return ClosingQuestion(text: texts.joined(separator: "\n"),
                               choices: options.compactMap { $0 as? String ?? ($0 as? [String: Any])?["label"] as? String })
    }

    private static func codexAction(_ tool: String) -> String {
        switch tool {
        case "Bash": loc("Komut çalıştırmak istiyor")
        case "apply_patch": loc("Dosya değiştirmek istiyor")
        case "request_permissions": loc("Ek izin istiyor")
        case "request_user_input": loc("Sana bir soru soruyor")
        default: loc("\(tool) aracını kullanmak istiyor")
        }
    }

    /// Neyin onaylandığı: komut ya da yama (`tool_input.command`); diğer araçlarda girdinin tamamı.
    private static func codexTarget(_ event: [String: Any]) -> String {
        let tool = event["tool_name"] as? String ?? ""
        let input = event["tool_input"] as? [String: Any] ?? [:]
        if let command = input["command"] as? String, !command.isEmpty { return command }
        if tool == "request_permissions" { return codexPermissions(input) }
        if let questions = input["questions"] as? [[String: Any]] {
            return questions.compactMap { $0["question"] as? String ?? $0["title"] as? String }.joined(separator: "\n")
        }
        return claudeTarget(tool: tool, input: input)
    }

    /// İstenen ek izinler: klasörler, internet ve Codex'in gerekçesi. Tanınmayan bir şey varsa girdinin tamamı görünür.
    private static func codexPermissions(_ input: [String: Any]) -> String {
        let permissions = input["permissions"] as? [String: Any] ?? [:]
        let files = permissions["file_system"] as? [String: Any] ?? [:]
        let known = Set(permissions.keys).isSubset(of: ["file_system", "network"]) && Set(files.keys).isSubset(of: ["read", "write"])
        guard known, !permissions.isEmpty else { return claudeTarget(tool: "request_permissions", input: input) }
        var lines = (files["write"] as? [String] ?? []).map { loc("Yazma: \($0)") }
        lines += (files["read"] as? [String] ?? []).map { loc("Okuma: \($0)") }
        if let network = permissions["network"], !(network is NSNull) { lines.append(loc("İnternet erişimi")) }
        if let reason = input["reason"] as? String, !reason.isEmpty { lines.append(reason) }
        return lines.joined(separator: "\n")
    }
}
