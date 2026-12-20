//
//  GeminiMessenger.swift
//  NotchPoint
//

import ApplicationServices
import Foundation

/// Çentikten bir Gemini (Antigravity) sohbetine mesaj gönderir: sohbeti kimliğiyle açar, mesaj kutusuna
/// klavye olaylarıyla yazar, "Send message" düğmesine basar. Gemini öne gelmez (ölçüldü: arka plandayken de
/// yazı kutuya giriyor ve gönder düğmesi çıkıyor).
enum GeminiMessenger {
    @concurrent
    nonisolated static func send(_ text: String, to conversationID: String, pid: pid_t) async -> SendOutcome {
        guard AXIsProcessTrusted() else { return .notTrusted }
        let app = AppAX.application(pid)
        guard !AppAX.isOutOfReach(app) else { return .windowHidden }
        guard await GeminiAX.openConversation(conversationID, in: app) else { return .conversationNotFound }

        guard let input = await messageInput(in: app) else { return .failed }
        if !AppAX.normalized(AppAX.string(input, "AXValue") ?? "").isEmpty { return .draftInBox }

        AppAX.focus(input)
        try? await Task.sleep(for: .milliseconds(150))
        AppAX.type(text, pid: pid)

        // Yazı eksiksiz girmediyse göndermeyiz (yarım mesaj gitmesin). Sabit 300 ms beklerken uzun bir mesaj
        // kutuda kalıp "taslak" olmuştu. Yazı tutana ya da 600 ms boyunca değişmeyene kadar beklenir.
        let wanted = AppAX.normalized(text)
        var current = ""
        var unchangedFor = 0
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(150))
            let value = AppAX.normalized(AppAX.string(input, "AXValue") ?? "")
            if value == wanted { current = value; break }
            unchangedFor = value == current ? unchangedFor + 1 : 0
            current = value
            if unchangedFor >= 4 { break }
        }
        guard current == wanted,
              let container = AppAX.parent(input),
              let sendButton = AppAX.elements(container, "AXChildren").first(where: {
                  AppAX.role($0) == "AXButton" && AppAX.string($0, "AXTitle") == "Send message"
              })
        else {
            // Kutu baştan boştu; içindeki yazı bizim yarım bıraktığımız: taslak olarak kalmasın.
            AppAX.focus(input)
            AppAX.clearFocusedText(pid: pid)
            return .failed
        }
        AppAX.press(sendButton)

        for _ in 0..<8 {
            try? await Task.sleep(for: .milliseconds(200))
            if AppAX.normalized(AppAX.string(input, "AXValue") ?? "").isEmpty { return .sent }
        }
        return .failed
    }

    /// Sohbetteki çalışmayı durdurur: sadece çalışırken görünen durdurma düğmesine basar ("Cancel"; sınıf adıyla
    /// bulunur, ölçüldü).
    @concurrent
    nonisolated static func stop(_ conversationID: String, pid: pid_t) async -> SendOutcome {
        guard AXIsProcessTrusted() else { return .notTrusted }
        let app = AppAX.application(pid)
        guard !AppAX.isOutOfReach(app) else { return .windowHidden }
        guard await GeminiAX.openConversation(conversationID, in: app) else { return .conversationNotFound }
        // Sohbet yeni açıldıysa düğme biraz sonra gelebilir.
        for _ in 0..<4 {
            if let button = AppAX.first(in: app, where: {
                AppAX.role($0) == "AXButton"
                    && (AppAX.attribute($0, "AXDOMClassList") as? [String])?.contains("agy-stop-button") == true
            }) {
                AppAX.press(button)
                return .sent
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return .failed
    }

    /// Sohbet yeni açıldıysa mesaj kutusu birkaç yüz ms sonra gelir.
    nonisolated private static func messageInput(in app: AXUIElement) async -> AXUIElement? {
        for _ in 0..<8 {
            if let input = AppAX.first(in: app, where: {
                AppAX.role($0) == "AXComboBox" && AppAX.string($0, "AXTitle") == "Message input"
            }) {
                return input
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return nil
    }
}
