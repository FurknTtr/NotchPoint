//
//  AppAX.swift
//  NotchPoint
//

import AppKit
import ApplicationServices

/// Ajan uygulamalarının penceresini (Gemini, Claude) Erişilebilirlik ile okuyup kullanmak için ortak yardımcılar.
/// Hepsi arka planda çalışır; AX çağrıları beklemeye girebilir (zaman sınırı 1 sn).
nonisolated enum AppAX {
    @MainActor
    static func pid(_ bundleID: String) -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier
    }

    static func application(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        return app
    }

    /// `AXWindows` sadece o anki masaüstündeki pencereleri veriyor: kullanıcı başka bir uygulamada tam ekrandayken boş
    /// dönüyor (ölçüldü). Ana ve odaktaki pencere o zaman da geliyor.
    static func windows(_ app: AXUIElement) -> [AXUIElement] {
        var windows = elements(app, "AXWindows")
        for name in ["AXMainWindow", "AXFocusedWindow"] {
            guard let value = attribute(app, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { continue }
            let window = value as! AXUIElement
            if !windows.contains(where: { CFEqual($0, window) }) { windows.append(window) }
        }
        return windows
    }

    /// Penceresi görünmeyen (arkada, başka masaüstünde) Chromium uygulamaları içeriğin eski halini veriyor; sayfaya odak
    /// verilince yenisi geliyor (ölçüldü: ~50 ms). Uygulama öne gelmez.
    static func refresh(_ app: AXUIElement) async {
        for window in windows(app) {
            var budget = 300
            visit(window, budget: &budget) { element in
                guard role(element) == "AXWebArea" else { return false }
                focus(element)
                return true
            }
        }
        try? await Task.sleep(for: .milliseconds(100))
    }

    /// Uygulama gizli (⌘H) ya da bütün pencereleri alta alınmış / kapalı: içine yazılan okunamıyor (ölçüldü).
    static func isOutOfReach(_ app: AXUIElement) -> Bool {
        attribute(app, "AXHidden") as? Bool == true
            || windows(app).allSatisfy { attribute($0, "AXMinimized") as? Bool == true }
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

    /// Yazıyı uygulamaya klavye olayı olarak gönderir (uygulama öne gelmez). Gemini'nin mesaj kutusu `AXValue`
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

    /// Sondan harf harf siler (⌫). Claude ⌘A'yı arka plandayken almıyor (ölçüldü).
    static func backspace(_ count: Int, pid: pid_t) {
        let source = CGEventSource(stateID: .hidSystemState)
        for _ in 0..<count {
            for down in [true, false] {
                CGEvent(keyboardEventSource: source, virtualKey: 51, keyDown: down)?.postToPid(pid)
            }
        }
    }

    static func pressReturn(pid: pid_t) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            CGEvent(keyboardEventSource: source, virtualKey: 36, keyDown: down)?.postToPid(pid)
        }
    }

    static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
