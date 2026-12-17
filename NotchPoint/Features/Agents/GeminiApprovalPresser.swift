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
/// görünür; değilse kenar çubuğundaki "Needs Input" sohbetleri sırayla açılıp aranır.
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

    static let bundleID = "com.google.GeminiMacOS"

    static func geminiPID() -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier
    }

    /// `target`: hook'tan gelen dosya yolu ya da komut; yalnız hedefi bununla tutan soru cevaplanır.
    @concurrent
    nonisolated static func answer(pid: pid_t, target: String, answer: Answer) async -> Outcome {
        guard AXIsProcessTrusted() else { return .notTrusted }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)

        if let prompt = findPrompt(in: app, target: target) {
            return await press(prompt, answer: answer, app: app, target: target)
        }
        for link in needsInputLinks(in: app) {
            AXUIElementPerformAction(link, kAXPressAction as CFString)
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
            AXUIElementPerformAction(skip, kAXPressAction as CFString)
            return await waitUntilGone(app: app, target: target)
        }
        // Sıraya değil yazıya göre: tam bir seçenek tutmazsa hiçbir şeye basılmaz.
        let matches = prompt.radios.filter { radio in
            let text = optionText(string(radio, "AXTitle") ?? "").lowercased()
            switch answer {
            case .once: return text.contains("allow this time")
            case .conversation: return text.contains("always allow") && text.contains("in this conversation")
            case .always: return text.contains("always allow") && !text.contains("in this conversation")
            case .deny: return false
            }
        }
        guard matches.count == 1, let choice = matches.first else { return .failed }
        AXUIElementPerformAction(choice, kAXPressAction as CFString)
        try? await Task.sleep(for: .milliseconds(150))
        AXUIElementPerformAction(prompt.submit, kAXPressAction as CFString)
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
        let wanted = normalized(target)
        guard !wanted.isEmpty else { return nil }
        var found: Prompt?
        var budget = 8000
        for window in elements(app, "AXWindows") {
            visit(window, depth: 0, budget: &budget) { element in
                guard string(element, "AXRole") == "AXRadioGroup",
                      let container = attribute(element, "AXParent").map({ $0 as! AXUIElement }),
                      texts(in: container).contains(where: { normalized($0).contains(wanted) })
                else { return false }
                let children = elements(element, "AXChildren")
                guard let submit = children.first(where: {
                    string($0, "AXRole") == "AXButton" && (string($0, "AXTitle") ?? "").hasPrefix("Submit")
                }) else { return false }
                var radios: [AXUIElement] = []
                var inner = 200
                visit(element, depth: 0, budget: &inner) { node in
                    if string(node, "AXRole") == "AXRadioButton" { radios.append(node) }
                    return false
                }
                guard !radios.isEmpty else { return false }
                let skip = children.first {
                    string($0, "AXRole") == "AXButton" && string($0, "AXTitle") == "Skip"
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
        for window in elements(app, "AXWindows") {
            visit(window, depth: 0, budget: &budget) { element in
                switch string(element, "AXRole") {
                case "AXHeading":
                    if collecting { return true }
                    collecting = string(element, "AXTitle") == "Needs Input"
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
        visit(element, depth: 0, budget: &budget) { node in
            for key in ["AXValue", "AXTitle"] {
                if let text = string(node, key), !text.isEmpty { result.append(text) }
            }
            return false
        }
        return result
    }

    nonisolated private static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: - AX yardımcıları

    /// Derinlemesine gezer; `body` `true` dönerse gezme biter.
    @discardableResult
    nonisolated private static func visit(_ element: AXUIElement, depth: Int, budget: inout Int,
                                          _ body: (AXUIElement) -> Bool) -> Bool {
        guard depth < 60, budget > 0 else { return false }
        budget -= 1
        if body(element) { return true }
        for child in elements(element, "AXChildren") {
            if visit(child, depth: depth + 1, budget: &budget, body) { return true }
        }
        return false
    }

    nonisolated private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    nonisolated private static func string(_ element: AXUIElement, _ name: String) -> String? {
        attribute(element, name) as? String
    }

    nonisolated private static func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
        attribute(element, name) as? [AXUIElement] ?? []
    }
}
