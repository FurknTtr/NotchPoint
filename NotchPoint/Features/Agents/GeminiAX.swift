//
//  GeminiAX.swift
//  NotchPoint
//

import AppKit
import ApplicationServices

/// Gemini penceresini Erişilebilirlik ile okuyup kullanmak için ortak yardımcılar (onay sorusu, mesaj gönderme).
/// Hepsi arka planda çalışır; AX çağrıları beklemeye girebilir (zaman sınırı 1 sn).
nonisolated enum GeminiAX {
    static let bundleID = "com.google.GeminiMacOS"

    @MainActor
    static func pid() -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier
    }

    static func application(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        return app
    }

    static func windows(_ app: AXUIElement) -> [AXUIElement] {
        elements(app, "AXWindows")
    }

    // MARK: - Okuma

    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    static func string(_ element: AXUIElement, _ name: String) -> String? {
        attribute(element, name) as? String
    }

    static func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
        attribute(element, name) as? [AXUIElement] ?? []
    }

    static func parent(_ element: AXUIElement) -> AXUIElement? {
        guard let value = attribute(element, "AXParent"), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static func url(_ element: AXUIElement) -> URL? {
        attribute(element, "AXURL") as? URL
    }

    static func role(_ element: AXUIElement) -> String? {
        string(element, "AXRole")
    }

    /// Derinlemesine gezer; `body` `true` dönerse gezme biter.
    @discardableResult
    static func visit(_ element: AXUIElement, depth: Int = 0, budget: inout Int, _ body: (AXUIElement) -> Bool) -> Bool {
        guard depth < 60, budget > 0 else { return false }
        budget -= 1
        if body(element) { return true }
        for child in elements(element, "AXChildren") {
            if visit(child, depth: depth + 1, budget: &budget, body) { return true }
        }
        return false
    }

    /// Pencerelerde ilk eşleşen öğe.
    static func first(in app: AXUIElement, budget: Int = 8000, where match: (AXUIElement) -> Bool) -> AXUIElement? {
        var found: AXUIElement?
        var remaining = budget
        for window in windows(app) {
            visit(window, budget: &remaining) { element in
                guard match(element) else { return false }
                found = element
                return true
            }
            if found != nil { break }
        }
        return found
    }

    // MARK: - Eylem

    static func press(_ element: AXUIElement) {
        AXUIElementPerformAction(element, kAXPressAction as CFString)
    }

    static func focus(_ element: AXUIElement) {
        AXUIElementSetAttributeValue(element, "AXFocused" as CFString, kCFBooleanTrue)
    }

    /// Yazıyı uygulamaya klavye olayı olarak gönderir (Gemini öne gelmez). Gemini'nin mesaj kutusu `AXValue`
    /// yazmayı kabul etmiyor, tuşları kabul ediyor (ölçüldü). Satır sonu ⇧⏎ olarak gider (⏎ göndermek demek).
    static func type(_ text: String, pid: pid_t) {
        let source = CGEventSource(stateID: .hidSystemState)
        for character in text {
            if character.isNewline {
                for down in [true, false] {
                    guard let event = CGEvent(keyboardEventSource: source, virtualKey: 36, keyDown: down) else { continue }
                    event.flags = .maskShift
                    event.postToPid(pid)
                }
                continue
            }
            var units = Array(String(character).utf16)
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units)
                event.postToPid(pid)
            }
        }
    }

    // MARK: - Sohbet

    /// Açık sohbetin kimliği: Gemini'nin içindeki web görünümünün adresi `…/c/<kimlik>` (ölçüldü).
    static func openConversationID(in app: AXUIElement) -> String? {
        guard let webArea = first(in: app, budget: 40, where: { role($0) == "AXWebArea" }),
              let url = url(webArea) else { return nil }
        let parts = url.pathComponents
        guard let index = parts.firstIndex(of: "c"), index + 1 < parts.count else { return nil }
        return parts[index + 1]
    }

    /// Sohbet ekranda değilse kenar çubuğundaki bağlantısına (adresi `/c/<kimlik>`) basar ve açılmasını bekler.
    static func openConversation(_ id: String, in app: AXUIElement) async -> Bool {
        if openConversationID(in: app) == id { return true }
        guard let link = first(in: app, budget: 3000, where: {
            role($0) == "AXLink" && url($0)?.pathComponents.suffix(2) == ["c", id]
        }) else { return false }
        press(link)
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(200))
            if openConversationID(in: app) == id { return true }
        }
        return false
    }

    /// Odaktaki yazı kutusunu boşaltır: ⌘A + ⌫ (uygulamaya klavye olayı olarak).
    static func clearFocusedText(pid: pid_t) {
        let source = CGEventSource(stateID: .hidSystemState)
        for (key, flags) in [(CGKeyCode(0), CGEventFlags.maskCommand), (CGKeyCode(51), CGEventFlags())] {
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
                event.flags = flags
                event.postToPid(pid)
            }
        }
    }

    static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
