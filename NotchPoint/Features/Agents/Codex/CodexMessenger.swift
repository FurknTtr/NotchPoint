//
//  CodexMessenger.swift
//  NotchPoint
//

import AppKit
import ApplicationServices

/// Çentikten ChatGPT uygulamasındaki bir Codex sohbetine mesaj gönderir ve çalışmayı durdurur (Erişilebilirlik izni
/// gerekir). Ölçülenler: pencere içeriği `AXEnhancedUserInterface` açılınca ~2 sn içinde görünüyor (`CodexContent`); açık sohbetin
/// kimliği hiçbir yerde yok, sadece başlığı var (pencerede ve kenar çubuğunda); tek `AXTextArea` mesaj kutusu
/// (izin sorusu açıkken yok).
enum CodexMessenger {
    static let bundleID = "com.openai.codex"

    static func send(_ text: String, toSession session: String, pid: pid_t) async -> SendOutcome {
        guard AXIsProcessTrusted() else { return .notTrusted }
        guard !AppAX.isOutOfReach(AppAX.application(pid)) else { return .windowHidden }
        return await withWindowContent(pid: pid) {
            guard let page = await reach(session: session, pid: pid) else { return .conversationNotFound }
            guard let input = page.input else { return .failed }
            return await AppWindow.write(text, into: input, pid: pid)
        }
    }

    static func stop(session: String, pid: pid_t) async -> SendOutcome {
        guard AXIsProcessTrusted() else { return .notTrusted }
        guard !AppAX.isOutOfReach(AppAX.application(pid)) else { return .windowHidden }
        return await withWindowContent(pid: pid) {
            guard await reach(session: session, pid: pid) != nil else { return .conversationNotFound }
            for _ in 0..<4 {
                if await pressStop(pid: pid) { return .sent }
                try? await Task.sleep(for: .milliseconds(250))
            }
            return .failed
        }
    }

    /// Açık izin sorusunda "Reddet" ya da "Bir kez izin ver"e basar. `reason` soruda yazmıyorsa basılmaz.
    static func answerPrompt(allow: Bool, reason: String, session: String, pid: pid_t) async -> SendOutcome {
        guard AXIsProcessTrusted() else { return .notTrusted }
        guard !AppAX.isOutOfReach(AppAX.application(pid)) else { return .windowHidden }
        return await withWindowContent(pid: pid) {
            guard await reach(session: session, pid: pid) != nil else { return .conversationNotFound }
            for _ in 0..<6 {
                if await pressPrompt(allow: allow, reason: reason, pid: pid) { return .sent }
                try? await Task.sleep(for: .milliseconds(250))
            }
            return .failed
        }
    }

    /// Çentikte Codex kartı görünürken çağrılır; görev iptal edilene (panel kapanana) kadar pencereyi hazır tutar.
    static func keepReady() async {
        guard AXIsProcessTrusted(), let pid = AppAX.pid(bundleID) else { return }
        await CodexContent.shared.begin(pid: pid)
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(60)) }
        await CodexContent.shared.end()
    }

    private static func withWindowContent(pid: pid_t, _ work: () async -> SendOutcome) async -> SendOutcome {
        await CodexContent.shared.begin(pid: pid)
        let outcome = await work()
        await CodexContent.shared.end()
        return outcome
    }

    /// Ekrandaki sohbet. İzin sorusu açıkken mesaj kutusu yok (ölçüldü).
    private struct Page {
        var input: AXUIElement?
    }

    private enum Screen {
        case loading
        case other
        case wanted(Page)
    }

    /// Sohbeti penceresinde açar, ChatGPT öne gelmez. Başlığı bilinmeyen ya da başka bir
    /// sohbetle aynı olan, kimliğini taşıyan adresle açılır (sadece ChatGPT öndeyse); yanlış sohbete yazılmaz.
    private static func reach(session: String, pid: pid_t) async -> Page? {
        let title = await uniqueTitle(session: session)
        switch await waitForScreen(title: title, pid: pid, attempts: 40, acceptsOther: true) {
        case .wanted(let page): return page
        case .loading: break
        case .other:
            if let title, await pressInSidebar(title: title, pid: pid),
               case .wanted(let page) = await waitForScreen(title: title, pid: pid, attempts: 25, acceptsOther: false) { return page }
        }
        return await openByLink(session: session, title: title, pid: pid)
    }

    private static func openByLink(session: String, title: String?, pid: pid_t) async -> Page? {
        guard let url = AgentInbox.codexLink(session: session), AppWindow.openIfInFront(url, pid: pid) else { return nil }
        guard let title else {
            // Başlıktan doğrulanamıyor: sayfanın değişmesi için beklenir.
            try? await Task.sleep(for: .seconds(1.5))
            for _ in 0..<40 {
                if let page = await look(title: nil, pid: pid).page { return page }
                try? await Task.sleep(for: .milliseconds(100))
            }
            return nil
        }
        if case .wanted(let page) = await waitForScreen(title: title, pid: pid, attempts: 40, acceptsOther: false) { return page }
        return nil
    }

    /// Sayfa yüklenince döner. `acceptsOther`: başka sohbet açıksa da beklemeden döner.
    private static func waitForScreen(title: String?, pid: pid_t, attempts: Int, acceptsOther: Bool) async -> Screen {
        for attempt in 0..<attempts {
            if attempt > 0 { try? await Task.sleep(for: .milliseconds(100)) }
            let (page, isWanted) = await look(title: title, pid: pid)
            guard let page else { continue }
            if isWanted { return .wanted(page) }
            if acceptsOther { return .other }
        }
        return .loading
    }

    /// Açık sayfa (mesaj kutusu ya da izin sorusu görünüyorsa) ve aranan başlıkta olup olmadığı.
    @concurrent
    nonisolated private static func look(title: String?, pid: pid_t) async -> (page: Page?, isWanted: Bool) {
        let app = AppAX.application(pid)
        await AppAX.refresh(app)
        var other: Page?
        for window in AppAX.windows(app) {
            var isWanted = false
            var page: Page?
            var budget = 12_000
            AppAX.visit(window, budget: &budget) { element in
                switch AppAX.role(element) {
                case "AXWebArea" where title != nil && AppAX.normalized(AppAX.string(element, "AXTitle") ?? "") == title:
                    isWanted = true
                case "AXTextArea" where hasClass(element, "ProseMirror"):
                    page = Page(input: element)
                case "AXGroup" where isPromptButtons(element):
                    page = Page(input: nil)
                default: break
                }
                return page != nil
            }
            if let page {
                if isWanted { return (page, true) }
                other = other ?? page
            }
        }
        return (other, false)
    }

    @concurrent
    nonisolated private static func pressInSidebar(title: String, pid: pid_t) async -> Bool {
        guard let row = AppAX.first(in: AppAX.application(pid), budget: 12_000, where: {
            AppAX.role($0) == "AXButton" && hasClass($0, "sidebar-item")
                && AppAX.normalized(AppAX.string($0, "AXTitle") ?? "") == title
        }) else { return false }
        AppAX.press(row)
        return true
    }

    /// Çalışırken Gönder'in yerine gelen düğme. Adı dile göre değişiyor, sınıfları değişmiyor (ölçüldü).
    @concurrent
    nonisolated private static func pressStop(pid: pid_t) async -> Bool {
        guard let button = AppAX.first(in: AppAX.application(pid), budget: 12_000, where: {
            AppAX.role($0) == "AXButton" && hasClass($0, "size-token-button-composer") && hasClass($0, "bg-neutral-solid")
        }) else { return false }
        AppAX.press(button)
        return true
    }

    /// İzin sorusunun düğmeleri: ilki "Reddet", ikincisi "Bir kez izin ver" (yanındaki ok ayrı bir menü). Adları dile
    /// göre değişiyor, sıraları ve grubun sınıfı değişmiyor (ölçüldü).
    @concurrent
    nonisolated private static func pressPrompt(allow: Bool, reason: String, pid: pid_t) async -> Bool {
        guard let group = AppAX.first(in: AppAX.application(pid), budget: 12_000, where: {
            AppAX.role($0) == "AXGroup" && isPromptButtons($0)
        }) else { return false }
        let reason = AppAX.normalized(reason)
        if !reason.isEmpty {
            guard let card = AppAX.parent(group) else { return false }
            var isSame = false
            var budget = 300
            AppAX.visit(card, budget: &budget) { element in
                isSame = AppAX.role(element) == "AXStaticText"
                    && AppAX.normalized(AppAX.string(element, "AXValue") ?? "").contains(reason)
                return isSame
            }
            guard isSame else { return false }
        }
        let buttons = AppAX.elements(group, "AXChildren").filter { AppAX.role($0) == "AXButton" }
        guard buttons.count == 2 else { return false }
        AppAX.press(buttons[allow ? 1 : 0])
        return true
    }

    nonisolated private static func isPromptButtons(_ element: AXUIElement) -> Bool {
        (AppAX.attribute(element, "AXDOMClassList") as? [String])?.contains { $0.hasPrefix("@max-md/approval-card") } == true
    }

    nonisolated private static func hasClass(_ element: AXUIElement, _ name: String) -> Bool {
        (AppAX.attribute(element, "AXDOMClassList") as? [String])?.contains(name) == true
    }

    /// Sohbetin başlığı, Codex'in kendi listesinden (`~/.codex/session_index.jsonl`; aynı kimliğin son satırı geçerli).
    /// Aynı başlıkta başka sohbet varsa `nil`.
    @concurrent
    nonisolated private static func uniqueTitle(session: String) async -> String? {
        let file = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/session_index.jsonl")
        guard let data = try? Data(contentsOf: file) else { return nil }
        var titles: [String: String] = [:]
        for line in data.split(separator: UInt8(ascii: "\n")) {
            guard let entry = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let id = entry["id"] as? String, let name = entry["thread_name"] as? String else { continue }
            titles[id] = AppAX.normalized(name)
        }
        guard let title = titles[session], !title.isEmpty, titles.values.filter({ $0 == title }).count == 1 else { return nil }
        return title
    }
}
