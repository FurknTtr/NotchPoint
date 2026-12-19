//
//  AppWindow.swift
//  NotchPoint
//

import AppKit
import ApplicationServices

/// Claude ve ChatGPT (Codex) penceresinde ortak işler: sohbeti arka planda açmak, mesaj kutusuna yazıp göndermek.
enum AppWindow {
    /// Adresi açar. Uygulamalar adresi alınca kendini öne alıyor (`activates` fark etmiyor, ölçüldü); önceki uygulamaya
    /// dönülür.
    static func openInBackground(_ url: URL, pid: pid_t) async {
        let previous = NSWorkspace.shared.frontmostApplication
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try? await NSWorkspace.shared.open(url, configuration: configuration)
        if let previous, previous.processIdentifier != pid { await giveFocusBack(to: previous, from: pid) }
    }

    /// Uygulama öne geçince (en çok 1 sn beklenir) önceki uygulamayı geri getirir.
    private static func giveFocusBack(to previous: NSRunningApplication, from pid: pid_t) async {
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(50))
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { continue }
            // Claude kendini art arda birkaç kez öne alıyor (ölçüldü: ~40 ms içinde üç kez).
            try? await Task.sleep(for: .milliseconds(100))
            AXUIElementSetAttributeValue(AppAX.application(previous.processIdentifier), "AXFrontmost" as CFString, kCFBooleanTrue)
            previous.activate()
            return
        }
    }

    /// Boş mesaj kutusuna klavye olaylarıyla yazar, ⏎ ile gönderir. Yazı eksik girerse gönderilmez, silinir.
    @concurrent
    nonisolated static func write(_ text: String, into input: AXUIElement, pid: pid_t) async -> SendOutcome {
        func value() -> String { AppAX.normalized(AppAX.string(input, "AXValue") ?? "") }
        guard value().isEmpty else { return .draftInBox }

        AppAX.focus(input)
        try? await Task.sleep(for: .milliseconds(200))
        AppAX.type(text, pid: pid)

        // Yazı tam girene ya da 600 ms değişmeyene kadar beklenir; eksikse gönderilmez.
        let wanted = AppAX.normalized(text)
        var current = ""
        var unchanged = 0
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(150))
            let now = value()
            unchanged = now == current ? unchanged + 1 : 0
            current = now
            if now == wanted || unchanged >= 4 { break }
        }
        guard current == wanted else {
            await erase(input, pid: pid)
            return .failed
        }
        AppAX.pressReturn(pid: pid)
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(200))
            if value() != wanted { return .sent }
        }
        await erase(input, pid: pid)
        return .failed
    }

    /// Kutu baştan boştu; içindeki yazı bizim bıraktığımız, taslak olarak kalmasın.
    @concurrent
    nonisolated private static func erase(_ input: AXUIElement, pid: pid_t) async {
        AppAX.focus(input)
        for _ in 0..<3 {
            let left = AppAX.string(input, "AXValue") ?? ""
            if AppAX.normalized(left).isEmpty { return }
            AppAX.backspace(left.count, pid: pid)
            try? await Task.sleep(for: .milliseconds(400))
        }
    }
}
