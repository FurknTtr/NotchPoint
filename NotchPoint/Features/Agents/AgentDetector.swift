//
//  AgentDetector.swift
//  NotchPoint
//

import AppKit

/// Desteklenen kodlama ajanları. Bir ajan ancak **uygulaması** kuruluysa bulunmuş sayılır; terminal araçları
/// (`claude`, `agy`, `codex`) bilerek aranmaz. Bazı ajanlar başka bir uygulamanın içinde gelir
/// (Antigravity → Gemini, Codex → yeni ChatGPT).
enum CodingAgent: String, CaseIterable, Identifiable {
    case claudeCode
    case antigravity
    case codex

    var id: Self { self }

    /// Marka adı, çevrilmez.
    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .antigravity: "Antigravity"
        case .codex: "Codex"
        }
    }

    /// Ajanı taşıyan uygulamaların paket kimlikleri. Uygulama yeri ve adı değişebilir, kimlik değişmez.
    var hostBundleIDs: [String] {
        switch self {
        // Claude uygulamasının Kod bölümü.
        case .claudeCode: ["com.anthropic.claudefordesktop"]
        // Ayrı Antigravity uygulaması, eski adıyla Antigravity IDE ve Ekim 2026'dan beri Gemini uygulaması.
        case .antigravity: ["com.google.antigravity", "com.google.antigravity-ide", "com.google.GeminiMacOS"]
        // Eski Codex uygulaması; Temmuz 2026'dan beri aynı kimliği ChatGPT uygulaması kullanıyor.
        // Sohbet için kalan "ChatGPT Classic" (com.openai.chat) bilerek yok.
        case .codex: ["com.openai.codex"]
        }
    }
}

/// Bu Mac'te bulunan bir ajan ve onu taşıyan kurulu uygulamalar.
struct FoundAgent: Identifiable {
    let agent: CodingAgent
    let apps: [HostApp]

    var id: CodingAgent { agent }

    struct HostApp {
        let bundleID: String
        /// Kullanıcının Finder'da gördüğü ad ("Gemini", "Claude").
        let name: String
        let url: URL
        let icon: NSImage
    }
}

/// Kurulu ajanları macOS'un uygulama kaydından (LaunchServices) paket kimliğiyle bulur. İzin istemez,
/// uygulama hangi klasörde olursa olsun bulur. Hızlı (bu Mac'te kimlik başına 0–4 ms).
@Observable
final class AgentDetector {
    static let shared = AgentDetector()

    private(set) var found: [FoundAgent] = []

    /// Uygulama klasörleri: kurulan ya da silinen uygulama olay üretir (sürekli sorgulama yok).
    @ObservationIgnored private let watchers = [FolderWatcher(), FolderWatcher()]

    private init() {}

    /// Bir kez bakar, sonra uygulama kurulup silindikçe kendiliğinden yenilenir.
    func start() {
        refresh()
        let folders = [URL(filePath: "/Applications"),
                       FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications")]
        for (watcher, folder) in zip(watchers, folders) {
            watcher.onChange = { [weak self] in
                self?.refresh()
                // Büyük uygulamanın kopyalanması ve macOS'un onu tanıması birkaç saniye sürebilir.
                Task {
                    try? await Task.sleep(for: .seconds(6))
                    self?.refresh()
                }
            }
            watcher.watch(folder)
        }
        // Kopyalama daha uzun sürdüyse ya da uygulama başka klasördeyse ilk açılışında yakalanır.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            MainActor.assumeIsolated {
                guard let bundleID, CodingAgent.allCases.contains(where: { $0.hostBundleIDs.contains(bundleID) }) else { return }
                self?.refresh()
            }
        }
    }

    func refresh() {
        found = CodingAgent.allCases.compactMap { agent in
            let apps = agent.hostBundleIDs.compactMap { Self.installedApp(bundleID: $0) }
            return apps.isEmpty ? nil : FoundAgent(agent: agent, apps: apps)
        }
    }

    /// Kayıt silinmiş uygulamayı bir süre daha tutabiliyor; Çöp'tekini ve diskte olmayanı sayma.
    private static func installedApp(bundleID: String) -> FoundAgent.HostApp? {
        let url = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID).first { url in
            !url.path.contains("/.Trash/") && FileManager.default.fileExists(atPath: url.path)
        }
        guard let url else { return nil }
        let name = (FileManager.default.displayName(atPath: url.path) as NSString).deletingPathExtension
        return .init(bundleID: bundleID, name: name, url: url, icon: NSWorkspace.shared.icon(forFile: url.path))
    }
}
