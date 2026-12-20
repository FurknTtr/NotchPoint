//
//  AppWindow.swift
//  NotchPoint
//

import AppKit
import ApplicationServices

/// Claude ve ChatGPT (Codex) penceresinde ortak işler: sohbeti adresiyle açmak, mesaj kutusuna yazıp göndermek.
enum AppWindow {
    /// Adresi açar ama sadece uygulama zaten öndeyse: uygulamalar adresi alınca kendini öne alıyor (`activates` fark
    /// etmiyor, ölçüldü), kullanıcıyı tam ekrandan çıkarıyordu. Açmadıysa `false`.
    static func openIfInFront(_ url: URL, pid: pid_t) -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
        return NSWorkspace.shared.open(url)
    }

    /// Boş mesaj kutusuna klavye olaylarıyla yazar, ⏎ ile gönderir. Yazı eksik girerse gönderilmez, silinir.
    @concurrent
    nonisolated static func write(_ text: String, into input: AXUIElement, pid: pid_t) async -> SendOutcome {
        func value() -> String { AppAX.normalized(AppAX.string(input, "AXValue") ?? "") }
        // Pencere görünmüyorken (arkada, başka masaüstünde) kutunun yeni hali ancak odak yeniden verilince geliyor (ölçüldü).
        func waitAndRefresh(_ milliseconds: Int) async {
            AppAX.focus(input)
            try? await Task.sleep(for: .milliseconds(milliseconds))
        }

        await waitAndRefresh(200)
        guard value().isEmpty else { return .draftInBox }
        AppAX.type(text, pid: pid)

        // Yazı tam girene ya da 600 ms değişmeyene kadar beklenir; eksikse gönderilmez.
        let wanted = AppAX.normalized(text)
        var current = ""
        var unchanged = 0
        for _ in 0..<60 {
            await waitAndRefresh(150)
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
            await waitAndRefresh(200)
            if value() != wanted { return .sent }
        }
        await erase(input, pid: pid)
        return .failed
    }

    /// Kutu baştan boştu; içindeki yazı bizim bıraktığımız, taslak olarak kalmasın.
    @concurrent
    nonisolated private static func erase(_ input: AXUIElement, pid: pid_t) async {
        for _ in 0..<3 {
            AppAX.focus(input)
            try? await Task.sleep(for: .milliseconds(100))
            let left = AppAX.string(input, "AXValue") ?? ""
            if AppAX.normalized(left).isEmpty { return }
            AppAX.backspace(left.count, pid: pid)
            try? await Task.sleep(for: .milliseconds(400))
        }
    }
}
