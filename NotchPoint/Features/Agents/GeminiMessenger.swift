//
//  GeminiMessenger.swift
//  NotchPoint
//

import ApplicationServices
import os

/// Çentikten bir Gemini (Antigravity) sohbetine mesaj gönderir: sohbeti kimliğiyle açar, mesaj kutusuna
/// klavye olaylarıyla yazar, "Send message" düğmesine basar. Gemini öne gelmez (ölçüldü: arka plandayken de
/// yazı kutuya giriyor ve gönder düğmesi çıkıyor).
enum GeminiMessenger {
    enum Outcome: Sendable {
        case sent
        /// Sohbet Gemini'nin kenar çubuğunda bulunamadı.
        case conversationNotFound
        /// Gemini'nin mesaj kutusunda yarım yazılmış bir taslak var; üzerine yazılmaz.
        case draftInBox
        /// Yazı kutuya tam girmedi ya da gönderilemedi.
        case failed
        case notTrusted
    }

    @concurrent
    nonisolated static func send(_ text: String, to conversationID: String, pid: pid_t) async -> Outcome {
        guard AXIsProcessTrusted() else { return .notTrusted }
        let app = GeminiAX.application(pid)
        guard await GeminiAX.openConversation(conversationID, in: app) else { return .conversationNotFound }

        guard let input = await messageInput(in: app) else { return .failed }
        if !GeminiAX.normalized(GeminiAX.string(input, "AXValue") ?? "").isEmpty { return .draftInBox }

        GeminiAX.focus(input)
        try? await Task.sleep(for: .milliseconds(150))
        GeminiAX.type(text, pid: pid)

        // Yazı eksiksiz girmediyse göndermeyiz (yarım mesaj gitmesin). Uzun bir mesaj kutuda kalıp "taslak"
        // oldu; tahmin: Gemini uzun yazıyı sabit 300 ms beklemeden geç işliyor (günlükle doğrulanacak).
        // Yazı tutana ya da 600 ms boyunca değişmeyene kadar beklenir.
        let wanted = GeminiAX.normalized(text)
        var current = ""
        var unchangedFor = 0
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(150))
            let value = GeminiAX.normalized(GeminiAX.string(input, "AXValue") ?? "")
            if value == wanted { current = value; break }
            unchangedFor = value == current ? unchangedFor + 1 : 0
            current = value
            if unchangedFor >= 4 { break }
        }
        guard current == wanted,
              let container = GeminiAX.parent(input),
              let sendButton = GeminiAX.elements(container, "AXChildren").first(where: {
                  GeminiAX.role($0) == "AXButton" && GeminiAX.string($0, "AXTitle") == "Send message"
              })
        else {
            // GEÇİCİ GÜNLÜK: neden tutmadığını ölçmek için (sebep bulununca silinecek).
            Logger(subsystem: "com.furkn.NotchPoint", category: "GeminiMessenger").notice(
                "send failed: wanted=\(wanted.count, privacy: .public) got=\(current.count, privacy: .public) diff=\(String(current.suffix(60)), privacy: .public) | \(String(wanted.suffix(60)), privacy: .public)"
            )
            // Kutu baştan boştu; içindeki yazı bizim yarım bıraktığımız: taslak olarak kalmasın.
            GeminiAX.focus(input)
            GeminiAX.clearFocusedText(pid: pid)
            return .failed
        }
        GeminiAX.press(sendButton)

        for _ in 0..<8 {
            try? await Task.sleep(for: .milliseconds(200))
            if GeminiAX.normalized(GeminiAX.string(input, "AXValue") ?? "").isEmpty { return .sent }
        }
        return .failed
    }

    /// Sohbet yeni açıldıysa mesaj kutusu birkaç yüz ms sonra gelir.
    nonisolated private static func messageInput(in app: AXUIElement) async -> AXUIElement? {
        for _ in 0..<8 {
            if let input = GeminiAX.first(in: app, where: {
                GeminiAX.role($0) == "AXComboBox" && GeminiAX.string($0, "AXTitle") == "Message input"
            }) {
                return input
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return nil
    }
}
