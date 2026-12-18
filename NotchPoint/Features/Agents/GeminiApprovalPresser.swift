//
//  GeminiApprovalPresser.swift
//  NotchPoint
//

import AppKit
import ApplicationServices

/// macOS Erişilebilirlik izni (yeni macOS'ta adı "Aygıt Denetimi ve Veri Erişimi"). Gemini'nin kendi onay
/// sorusuna çentikten cevap vermek için gerekiyor: Antigravity hook'ları korumalı alan / workspace dışı onayı
/// devralamıyor (ölçüldü).
@Observable
final class AccessibilityAccess {
    static let shared = AccessibilityAccess()

    private(set) var isTrusted = AXIsProcessTrusted()

    private init() {}

    func refresh() {
        isTrusted = AXIsProcessTrusted()
    }

    /// NotchPoint'i sistem listesine ekletir (sistemin kendi sorusu) ve ilgili ayar sayfasını açar.
    func request() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        isTrusted = AXIsProcessTrustedWithOptions(options)
        guard !isTrusted,
              let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        else { return }
        NSWorkspace.shared.open(url)
    }
}

/// Gemini penceresindeki onay sorusunu bulup cevaplar. Ölçülen yapı (Gemini 1.156): soru bir `AXRadioGroup`;
/// seçenekler `AXRadioButton` ("1 Yes, allow this time" … "4 No"), aynı grupta "Submit ↵" düğmesi; sorunun
/// hedefi (dosya yolu / komut) grubun üstündeki kapta yazı olarak duruyor. Soru sadece o sohbet ekrandayken
/// görünür; değilse önce o sohbet (kimliğiyle), olmazsa "Needs Input" sohbetleri sırayla açılıp aranır.
enum GeminiApprovalPresser {
    enum Outcome: Sendable {
        case pressed
        /// Soru bulunamadı (cevaplanmış ya da Gemini sormadan çalıştırmış olabilir).
        case notFound
        /// Düğmelere basıldı ama soru ekrandan kalkmadı.
        case failed
        case notTrusted
    }

    /// Gemini'nin seçenekleri: üç izin (bu sefer / bu sohbette hep / her zaman) ve ret. Ret "Skip" düğmesidir:
    /// ölçüldü, ajana mesajsız "user denied permission … Proceed without performing this action" gidiyor.
    /// ("No" seçeneği ise yanındaki açıklama kutusu dolmadan Submit'i açmıyor.)
    enum Answer: Sendable {
        case once, conversation, always, deny
    }

    /// `target`: hook'tan gelen dosya yolu ya da komut; yalnız hedefi bununla tutan soru cevaplanır.
    @concurrent
    nonisolated static func answer(pid: pid_t, conversationID: String?, target: String, answer: Answer) async -> Outcome {
        guard AXIsProcessTrusted() else { return .notTrusted }
        let app = GeminiAX.application(pid)

        if let prompt = findPrompt(in: app, target: target) {
            return await press(prompt, answer: answer, app: app, target: target)
        }
        if let conversationID, await GeminiAX.openConversation(conversationID, in: app) {
            for _ in 0..<8 {
                if let prompt = findPrompt(in: app, target: target) {
                    return await press(prompt, answer: answer, app: app, target: target)
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        for link in needsInputLinks(in: app) {
            GeminiAX.press(link)
            for _ in 0..<8 {
                try? await Task.sleep(for: .milliseconds(250))
                if let prompt = findPrompt(in: app, target: target) {
                    return await press(prompt, answer: answer, app: app, target: target)
                }
            }
        }
        return .notFound
    }

    // MARK: - Basma

    nonisolated private struct Prompt {
        let radios: [AXUIElement]
        let submit: AXUIElement
        let skip: AXUIElement?
    }

    nonisolated private static func press(_ prompt: Prompt, answer: Answer, app: AXUIElement, target: String) async -> Outcome {
        if answer == .deny {
            guard let skip = prompt.skip else { return .failed }
            GeminiAX.press(skip)
            return await waitUntilGone(app: app, target: target)
        }
        // Sıraya değil yazıya göre: tam bir seçenek tutmazsa hiçbir şeye basılmaz.
        let matches = prompt.radios.filter { radio in
            let text = optionText(GeminiAX.string(radio, "AXTitle") ?? "").lowercased()
            switch answer {
            case .once: return text.contains("allow this time")
            case .conversation: return text.contains("always allow") && text.contains("in this conversation")
            case .always: return text.contains("always allow") && !text.contains("in this conversation")
            case .deny: return false
            }
        }
        guard matches.count == 1, let choice = matches.first else { return .failed }
        GeminiAX.press(choice)
        try? await Task.sleep(for: .milliseconds(150))
        GeminiAX.press(prompt.submit)
        return await waitUntilGone(app: app, target: target)
    }

    nonisolated private static func waitUntilGone(app: AXUIElement, target: String) async -> Outcome {
        for _ in 0..<6 {
            try? await Task.sleep(for: .milliseconds(250))
            if findPrompt(in: app, target: target) == nil { return .pressed }
        }
        return .failed
    }

    /// "4 No" → "No".
    nonisolated private static func optionText(_ title: String) -> String {
        String(title.drop { $0.isNumber || $0 == " " })
    }

    // MARK: - Arama

    nonisolated private static func findPrompt(in app: AXUIElement, target: String) -> Prompt? {
        let wanted = GeminiAX.normalized(target)
        guard !wanted.isEmpty else { return nil }
        var found: Prompt?
        var budget = 8000
        for window in GeminiAX.windows(app) {
            GeminiAX.visit(window, budget: &budget) { element in
                guard GeminiAX.role(element) == "AXRadioGroup",
                      let container = GeminiAX.parent(element),
                      texts(in: container).contains(where: { GeminiAX.normalized($0).contains(wanted) })
                else { return false }
                let children = GeminiAX.elements(element, "AXChildren")
                guard let submit = children.first(where: {
                    GeminiAX.role($0) == "AXButton" && (GeminiAX.string($0, "AXTitle") ?? "").hasPrefix("Submit")
                }) else { return false }
                var radios: [AXUIElement] = []
                var inner = 200
                GeminiAX.visit(element, budget: &inner) { node in
                    if GeminiAX.role(node) == "AXRadioButton" { radios.append(node) }
                    return false
                }
                guard !radios.isEmpty else { return false }
                let skip = children.first {
                    GeminiAX.role($0) == "AXButton" && GeminiAX.string($0, "AXTitle") == "Skip"
                }
                found = Prompt(radios: radios, submit: submit, skip: skip)
                return true
            }
            if found != nil { break }
        }
        return found
    }

    /// Kenar çubuğunda "Needs Input" başlığından sonraki sohbet bağlantıları (bir sonraki başlığa kadar).
    nonisolated private static func needsInputLinks(in app: AXUIElement) -> [AXUIElement] {
        var links: [AXUIElement] = []
        var collecting = false
        var budget = 3000
        for window in GeminiAX.windows(app) {
            GeminiAX.visit(window, budget: &budget) { element in
                switch GeminiAX.role(element) {
                case "AXHeading":
                    if collecting { return true }
                    collecting = GeminiAX.string(element, "AXTitle") == "Needs Input"
                case "AXLink" where collecting:
                    links.append(element)
                default:
                    break
                }
                return false
            }
        }
        return links
    }

    nonisolated private static func texts(in element: AXUIElement) -> [String] {
        var result: [String] = []
        var budget = 300
        GeminiAX.visit(element, budget: &budget) { node in
            for key in ["AXValue", "AXTitle"] {
                if let text = GeminiAX.string(node, key), !text.isEmpty { result.append(text) }
            }
            return false
        }
        return result
    }
}
