//
//  GeminiQuestionPresser.swift
//  NotchPoint
//

import ApplicationServices

/// Gemini'nin seçenekli sorusunu (`ask_question`) kendi penceresinde cevaplar. Ölçülen yapı (Gemini 1.156): soru
/// yazısı, altında seçenekler ("1 Sarı" … son sırada adı boş olan kendi cevabın + `AXTextArea`), "Skip" ve "Submit ↵".
enum GeminiQuestionPresser {
    struct Reply: Sendable {
        let question: String
        let labels: [String]
        let typed: String
    }

    @concurrent
    nonisolated static func answer(pid: pid_t, conversationID: String, replies: [Reply]) async -> GeminiApprovalPresser.Outcome {
        guard AXIsProcessTrusted() else { return .notTrusted }
        guard let first = replies.first else { return .failed }
        let app = AppAX.application(pid)
        if form(for: first.question, in: app) == nil {
            _ = await GeminiAX.openConversation(conversationID, in: app)
        }
        for (index, reply) in replies.enumerated() {
            guard let form = await waitForForm(reply.question, in: app) else {
                if AppAX.isOutOfReach(app) { return .windowHidden }
                return index == 0 ? .notFound : .failed
            }
            guard await fill(form, with: reply, pid: pid), let proceed = form.proceed else { return .failed }
            AppAX.press(proceed)
            guard await waitUntilGone(reply.question, in: app) else { return .failed }
        }
        return .pressed
    }

    // MARK: - Doldurma

    /// Seçenekler sıraya değil yazıya göre bulunur; biri bile tutmazsa hiçbir şey gönderilmez.
    nonisolated private static func fill(_ form: Form, with reply: Reply, pid: pid_t) async -> Bool {
        var picks: [AXUIElement] = []
        for label in reply.labels {
            let matches = form.choices.filter { $0.label == AppAX.normalized(label) }
            guard matches.count == 1 else { return false }
            picks.append(matches[0].element)
        }
        for pick in picks where AppAX.attribute(pick, "AXValue") as? Int != 1 {
            AppAX.press(pick)
            try? await Task.sleep(for: .milliseconds(150))
        }
        if !reply.typed.isEmpty {
            guard let field = form.ownAnswer else { return false }
            AppAX.focus(field)
            try? await Task.sleep(for: .milliseconds(150))
            AppAX.type(reply.typed, pid: pid)
            let wanted = AppAX.normalized(reply.typed)
            for _ in 0..<30 {
                try? await Task.sleep(for: .milliseconds(150))
                if AppAX.normalized(AppAX.string(field, "AXValue") ?? "") == wanted { return true }
            }
            return false
        }
        return true
    }

    // MARK: - Arama

    nonisolated private struct Form {
        var choices: [(label: String, element: AXUIElement)] = []
        var ownAnswer: AXUIElement?
        var proceed: AXUIElement?
        var hasQuestion = false
    }

    /// "Skip" düğmesinin üstündeki kap, soru yazısını içeriyorsa o sorunun formudur.
    nonisolated private static func form(for question: String, in app: AXUIElement) -> Form? {
        guard let skip = AppAX.first(in: app, where: { AppAX.role($0) == "AXButton" && AppAX.string($0, "AXTitle") == "Skip" }),
              let group = AppAX.parent(skip), let box = AppAX.parent(group) else { return nil }
        let wanted = AppAX.normalized(question)
        var form = Form()
        var budget = 500
        AppAX.visit(box, budget: &budget) { element in
            let title = AppAX.string(element, "AXTitle") ?? ""
            switch AppAX.role(element) {
            case "AXStaticText":
                if AppAX.normalized(AppAX.string(element, "AXValue") ?? "").contains(wanted) { form.hasQuestion = true }
            case "AXRadioButton", "AXCheckBox":
                form.choices.append((AppAX.normalized(GeminiApprovalPresser.optionText(title)), element))
            case "AXTextArea":
                form.ownAnswer = element
            case "AXButton" where ["Submit", "Next", "Continue"].contains { title.hasPrefix($0) }:
                form.proceed = element
            default:
                break
            }
            return false
        }
        return form.hasQuestion ? form : nil
    }

    nonisolated private static func waitForForm(_ question: String, in app: AXUIElement) async -> Form? {
        for _ in 0..<8 {
            if let form = form(for: question, in: app) { return form }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return nil
    }

    nonisolated private static func waitUntilGone(_ question: String, in app: AXUIElement) async -> Bool {
        for _ in 0..<8 {
            try? await Task.sleep(for: .milliseconds(250))
            if form(for: question, in: app) == nil { return true }
        }
        return false
    }
}
