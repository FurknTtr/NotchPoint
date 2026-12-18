//
//  ClaudeMessenger.swift
//  NotchPoint
//

import AppKit
import ApplicationServices

/// Çentikten Claude uygulamasındaki bir oturuma mesaj gönderir (Erişilebilirlik izni gerekir): oturum ekranda
/// değilse kenar çubuğundan (olmazsa kendi adresiyle) açar, mesaj kutusuna klavye olaylarıyla yazar, ⏎ ile gönderir. Ölçülenler: açık oturumun kimliği web
/// görünümünün adresinde (`…/local_…`), oturumda tek `AXTextArea` mesaj kutusu, yazı Claude arka plandayken de giriyor.
enum ClaudeMessenger {
    static let bundleID = "com.anthropic.claudefordesktop"

    /// Oturumu açan adres; izin gerektirmez.
    static func link(session: String) -> URL? {
        var link = URLComponents(string: "claude://code/continue")
        link?.queryItems = [URLQueryItem(name: "session", value: session)]
        return link?.url
    }

    static func send(_ text: String, toSession session: String, transcript: String?, pid: pid_t) async -> SendOutcome {
        guard AXIsProcessTrusted() else { return .notTrusted }
        guard let input = await reach(session: session, transcript: transcript, pid: pid) else { return .conversationNotFound }
        return await write(text, into: input, pid: pid)
    }

    /// Oturumdaki çalışmayı durdurur: mesaj kutusunun yanındaki durdurma düğmesine basar. Düğmenin adı uygulamanın
    /// diline göre değişiyor, kısayolu (`Escape`) değişmiyor (ölçüldü).
    static func stop(session: String, transcript: String?, pid: pid_t) async -> SendOutcome {
        guard AXIsProcessTrusted() else { return .notTrusted }
        guard await reach(session: session, transcript: transcript, pid: pid) != nil else { return .conversationNotFound }
        // Oturum yeni açıldıysa düğme mesaj kutusundan biraz sonra gelebilir.
        for _ in 0..<4 {
            if await pressStop(session: session, pid: pid) { return .sent }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return .failed
    }

    @concurrent
    nonisolated private static func pressStop(session: String, pid: pid_t) async -> Bool {
        let app = AppAX.application(pid)
        for window in AppAX.windows(app) {
            var isOpen = false
            var isPastInput = false
            var button: AXUIElement?
            var budget = 12_000
            AppAX.visit(window, budget: &budget) { element in
                switch AppAX.role(element) {
                case "AXWebArea" where AppAX.url(element)?.pathComponents.contains(session) == true: isOpen = true
                case "AXTextArea" where isOpen: isPastInput = true
                case "AXButton" where isPastInput && AppAX.string(element, "AXKeyShortcutsValue") == "Escape":
                    button = element
                    return true
                default: break
                }
                return false
            }
            if let button {
                AppAX.press(button)
                return true
            }
        }
        return false
    }

    /// Oturumu (gerekirse arka planda açarak) ekrana getirir, mesaj kutusunu döner.
    private static func reach(session: String, transcript: String?, pid: pid_t) async -> AXUIElement? {
        var input = await findInput(session: session, pid: pid, attempts: 4)
        if input == nil, let transcript, let title = await ClaudeTranscript.title(path: transcript),
           await openFromSidebar(session: session, title: title, pid: pid) {
            input = await findInput(session: session, pid: pid, attempts: 8)
        }
        if input == nil, let url = link(session: session) {
            // Claude adresi alınca kendini öne alıyor (`activates` fark etmiyor, ölçüldü); önceki uygulamaya dönülür.
            let previous = NSWorkspace.shared.frontmostApplication
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            _ = try? await NSWorkspace.shared.open(url, configuration: configuration)
            if let previous, previous.processIdentifier != pid { await giveFocusBack(to: previous, from: pid) }
            input = await findInput(session: session, pid: pid, attempts: 20)
        }
        return input
    }

    /// Claude öne geçince (en çok 1 sn beklenir) önceki uygulamayı geri getirir.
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

    /// Oturumu kenar çubuğundaki satırına basarak açar; Claude öne gelmez. Satırda oturumun kimliği yok, sadece
    /// başlığı (ardından "Çalışıyor" gibi durumu) var: başlığı tutanlar denenir, doğrusu açılan adresten anlaşılır.
    @concurrent
    nonisolated private static func openFromSidebar(session: String, title: String, pid: pid_t) async -> Bool {
        let app = AppAX.application(pid)
        let title = AppAX.normalized(title)
        var rows: [(name: String, element: AXUIElement)] = []
        var budget = 12_000
        for window in AppAX.windows(app) {
            AppAX.visit(window, budget: &budget) { element in
                guard AppAX.role(element) == "AXLink",
                      (AppAX.attribute(element, "AXDOMClassList") as? [String])?.contains("sb-row-main") == true else { return false }
                let name = AppAX.normalized(AppAX.string(element, "AXTitle") ?? "")
                if name == title || name.hasPrefix(title + " ") { rows.append((name, element)) }
                return false
            }
        }
        // En kısası başlığın kendisine en yakın olan (çatallanan oturum aynı başlıkla başlıyor).
        for row in rows.sorted(by: { $0.name.count < $1.name.count }).prefix(3) {
            AppAX.press(row.element)
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(150))
                if isOpen(session, in: app) { return true }
            }
        }
        return false
    }

    nonisolated private static func isOpen(_ session: String, in app: AXUIElement) -> Bool {
        AppAX.first(in: app, budget: 200) {
            AppAX.role($0) == "AXWebArea" && AppAX.url($0)?.pathComponents.contains(session) == true
        } != nil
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
