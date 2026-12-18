//
//  ClaudeMessenger.swift
//  NotchPoint
//

import AppKit
import ApplicationServices

/// Çentikten Claude uygulamasındaki bir oturuma mesaj gönderir (Erişilebilirlik izni gerekir): oturumu kendi
/// adresiyle açar, mesaj kutusuna klavye olaylarıyla yazar, ⏎ ile gönderir. Ölçülenler: açık oturumun kimliği web
/// görünümünün adresinde (`…/local_…`), oturumda tek `AXTextArea` mesaj kutusu, yazı Claude arka plandayken de giriyor.
enum ClaudeMessenger {
    static let bundleID = "com.anthropic.claudefordesktop"

    /// Oturumu açan adres; izin gerektirmez.
    static func link(session: String) -> URL? {
        var link = URLComponents(string: "claude://code/continue")
        link?.queryItems = [URLQueryItem(name: "session", value: session)]
        return link?.url
    }

    static func send(_ text: String, toSession session: String, pid: pid_t) async -> SendOutcome {
        guard AXIsProcessTrusted() else { return .notTrusted }
        var input = await findInput(session: session, pid: pid, attempts: 4)
        if input == nil, let url = link(session: session) {
            // Oturum ekranda değil: Claude'u öne getirmeden aç.
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            _ = try? await NSWorkspace.shared.open(url, configuration: configuration)
            input = await findInput(session: session, pid: pid, attempts: 20)
        }
        guard let input else { return .conversationNotFound }
        return await write(text, into: input, pid: pid)
    }

    /// Oturumun açık olduğu pencerenin mesaj kutusu. Claude pencere içeriğini ancak istenince dışarı açıyor
    /// (`AXManualAccessibility`), gelmesi biraz sürüyor.
    @concurrent
    nonisolated private static func findInput(session: String, pid: pid_t, attempts: Int) async -> AXUIElement? {
        let app = AppAX.application(pid)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        for _ in 0..<attempts {
            for window in AppAX.windows(app) {
                var isOpen = false
                var input: AXUIElement?
                var budget = 12_000
                AppAX.visit(window, budget: &budget) { element in
                    switch AppAX.role(element) {
                    case "AXWebArea" where AppAX.url(element)?.pathComponents.contains(session) == true: isOpen = true
                    case "AXTextArea" where isOpen: input = element
                    default: break
                    }
                    return false
                }
                if let input {
                    // Klavye olayları uygulamanın ana penceresine gider; birden çok pencerede doğrusu ana olsun.
                    AXUIElementSetAttributeValue(window, "AXMain" as CFString, kCFBooleanTrue)
                    return input
                }
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return nil
    }

    @concurrent
    nonisolated private static func write(_ text: String, into input: AXUIElement, pid: pid_t) async -> SendOutcome {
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
    nonisolated static func erase(_ input: AXUIElement, pid: pid_t) async {
        AppAX.focus(input)
        for _ in 0..<3 {
            let left = AppAX.string(input, "AXValue") ?? ""
            if AppAX.normalized(left).isEmpty { return }
            AppAX.backspace(left.count, pid: pid)
            try? await Task.sleep(for: .milliseconds(400))
        }
    }
}
