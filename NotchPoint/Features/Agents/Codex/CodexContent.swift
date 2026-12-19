//
//  CodexContent.swift
//  NotchPoint
//

import ApplicationServices

/// ChatGPT penceresinin içeriğini Erişilebilirlik'e açıp kapatır. Açılması zaman aldığı için çentikte Codex kartı
/// görünürken hazır tutulur; sürekli açık bırakılmaz, uygulama ekran okuyucu var sanıyor.
actor CodexContent {
    static let shared = CodexContent()

    private static let attribute = "AXEnhancedUserInterface"
    /// Panel kapanıp hemen açılırsa yeniden beklenmesin.
    private static let linger: Duration = .seconds(10)

    private var users = 0
    /// Biz açtıysak hangi süreçte; başkası açtıysa (VoiceOver) dokunulmaz.
    private var openedIn: pid_t?
    private var closing: Task<Void, Never>?

    /// Her `begin` için bir `end` çağrılır.
    func begin(pid: pid_t) {
        users += 1
        closing?.cancel()
        let app = AppAX.application(pid)
        guard AppAX.attribute(app, Self.attribute) as? Bool != true else { return }
        AXUIElementSetAttributeValue(app, Self.attribute as CFString, kCFBooleanTrue)
        openedIn = pid
    }

    func end() {
        users -= 1
        guard users == 0, openedIn != nil else { return }
        closing = Task {
            try? await Task.sleep(for: Self.linger)
            if !Task.isCancelled { close() }
        }
    }

    private func close() {
        guard users == 0, let pid = openedIn else { return }
        AXUIElementSetAttributeValue(AppAX.application(pid), Self.attribute as CFString, kCFBooleanFalse)
        openedIn = nil
    }
}
