//
//  ClaudeMessenger.swift
//  NotchPoint
//

import AppKit
import ApplicationServices

/// Çentikten Claude uygulamasındaki bir oturuma mesaj gönderir (Erişilebilirlik izni gerekir): oturum ekranda
/// değilse kenar çubuğundan (olmazsa ve Claude öndeyse kendi adresiyle) açar, mesaj kutusuna klavye olaylarıyla yazar, ⏎ ile gönderir. Ölçülenler: açık oturumun kimliği web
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
        guard !AppAX.isOutOfReach(AppAX.application(pid)) else { return .windowHidden }
        guard let input = await reach(session: session, transcript: transcript, pid: pid) else { return .conversationNotFound }
        return await AppWindow.write(text, into: input, pid: pid)
    }

    /// Oturumdaki çalışmayı durdurur: mesaj kutusunun yanındaki durdurma düğmesine basar. Düğmenin adı uygulamanın
    /// diline göre değişiyor, kısayolu (`Escape`) değişmiyor (ölçüldü).
    static func stop(session: String, transcript: String?, pid: pid_t) async -> SendOutcome {
        guard AXIsProcessTrusted() else { return .notTrusted }
        guard !AppAX.isOutOfReach(AppAX.application(pid)) else { return .windowHidden }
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
        await AppAX.refresh(app)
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

    /// Oturumu Claude'un penceresinde açar (Claude öne gelmez), mesaj kutusunu döner.
    private static func reach(session: String, transcript: String?, pid: pid_t) async -> AXUIElement? {
        var input = await findInput(session: session, pid: pid, attempts: 4)
        if input == nil, let transcript, let title = await ClaudeTranscript.title(path: transcript),
           await openFromSidebar(session: session, title: title, pid: pid) {
            input = await findInput(session: session, pid: pid, attempts: 8)
        }
        if input == nil, let url = link(session: session), AppWindow.openIfInFront(url, pid: pid) {
            input = await findInput(session: session, pid: pid, attempts: 20)
        }
        return input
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
            for _ in 0..<15 {
                await AppAX.refresh(app)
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
            await AppAX.refresh(app)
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
                    // Klavye olayları uygulamanın ana penceresine gider; birden çok pencerede doğrusu ana olsun. Zaten
                    // anaysa dokunulmaz: pencereyi öbür uygulamaların önüne çıkarıyor (ölçüldü).
                    if AppAX.attribute(window, "AXMain") as? Bool != true {
                        AXUIElementSetAttributeValue(window, "AXMain" as CFString, kCFBooleanTrue)
                    }
                    return input
                }
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return nil
    }
}
