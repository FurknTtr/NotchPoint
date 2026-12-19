//
//  GeminiAX.swift
//  NotchPoint
//

import ApplicationServices

/// Gemini penceresinde sohbet bulma ve açma.
nonisolated enum GeminiAX {
    static let bundleID = "com.google.GeminiMacOS"

    @MainActor
    static func pid() -> pid_t? { AppAX.pid(bundleID) }

    // MARK: - Sohbet

    /// Açık sohbetin kimliği: Gemini'nin içindeki web görünümünün adresi `…/c/<kimlik>` (ölçüldü).
    static func openConversationID(in app: AXUIElement) -> String? {
        guard let webArea = AppAX.first(in: app, budget: 40, where: { AppAX.role($0) == "AXWebArea" }),
              let url = AppAX.url(webArea) else { return nil }
        let parts = url.pathComponents
        guard let index = parts.firstIndex(of: "c"), index + 1 < parts.count else { return nil }
        return parts[index + 1]
    }

    /// Sohbet ekranda değilse kenar çubuğundaki bağlantısına (adresi `/c/<kimlik>`) basar ve açılmasını bekler.
    static func openConversation(_ id: String, in app: AXUIElement) async -> Bool {
        if openConversationID(in: app) == id { return true }
        guard let link = AppAX.first(in: app, budget: 3000, where: {
            AppAX.role($0) == "AXLink" && AppAX.url($0)?.pathComponents.suffix(2) == ["c", id]
        }) else { return false }
        AppAX.press(link)
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(200))
            if openConversationID(in: app) == id { return true }
        }
        return false
    }
}
