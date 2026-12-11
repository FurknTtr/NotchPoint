//
//  AppSettings.swift
//  NotchPoint
//

import Foundation

/// Uygulama ayarları. Her değişiklikte `settings.json` dosyasına yazılır.
@Observable
final class AppSettings {
    static let shared = AppSettings()

    /// Dosyalar sekmesinde gösterilecek klasör. `nil` ise İndirilenler.
    var filesFolderPath: String? = nil {
        didSet { save() }
    }

    var filesFolderURL: URL {
        filesFolderPath.map { URL(filePath: $0, directoryHint: .isDirectory) } ?? Self.defaultFilesFolder
    }

    static var defaultFilesFolder: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    /// Konum menüsündeki favori klasörler, kullanıcının belirlediği sırayla.
    var favoriteFolderPaths: [String] = AppSettings.defaultFavoritePaths {
        didSet { save() }
    }

    var favoriteFolderURLs: [URL] {
        favoriteFolderPaths.map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    /// İlk açılışta favoriler boş kalmasın diye.
    static var defaultFavoritePaths: [String] {
        [FileLocations.home, FileLocations.desktop, FileLocations.documents, FileLocations.downloads]
            .map(\.normalizedPath)
    }

    /// Sekme başına panel boyutu (NotchTab.rawValue → boyut).
    /// Seçilmemişse Dosyalar ve AI Büyük, diğerleri Orta.
    var panelSizes: [String: PanelSize] = [:] {
        didSet { save() }
    }

    func panelSize(for tab: NotchTab) -> PanelSize {
        panelSizes[tab.rawValue] ?? (tab == .files || tab == .ai ? .large : .medium)
    }

    func setPanelSize(_ size: PanelSize, for tab: NotchTab) {
        panelSizes[tab.rawValue] = size
    }

    /// Pano: bu kelime sayısını geçen metinler ayrıca dosya olarak da kaydedilir (sürüklenebilir).
    var clipboardWordLimit: Int = AppSettings.defaultClipboardWordLimit {
        didSet { save() }
    }

    static let defaultClipboardWordLimit = 150

    /// Pano çevirisinin varsayılan hedef dili (BCP-47, ör. "tr").
    /// Metin zaten bu dildeyse İngilizceye (hedef İngilizceyse Türkçeye) çevrilir.
    var translationTargetLanguage: String = "tr" {
        didSet { save() }
    }

    /// AI sekmesi: açılışta seçili sağlayıcı (AIProvider.rawValue).
    var aiProvider: String = "claude" {
        didSet { save() }
    }

    /// Claude: her yeni sohbetin varsayılan modeli ve düşünme seviyesi.
    var aiModel: String = "sonnet" {
        didSet { save() }
    }

    var aiEffort: String = "medium" {
        didSet { save() }
    }

    /// Gemini (Antigravity CLI): varsayılan model (düşünme seviyesi adın içinde).
    var aiGeminiModel: String = AntigravityCLI.defaultModel {
        didSet { save() }
    }

    /// Müzik sekmesinde sözler açık mı (sekmedeki "Sözler" baloncuğu; son seçim hatırlanır).
    var musicShowsLyrics: Bool = false {
        didSet { save() }
    }

    /// Spotify Web API: kullanıcının developer.spotify.com'da açtığı uygulamanın Client ID'si (gizli değil).
    var spotifyClientID: String = "" {
        didSet { save() }
    }

    /// Açık panelde Ayarlar dişlisinin yanında Caffeinate anahtarı görünsün mü.
    /// Gizlenince Caffeinate de kapatılır (görünmeyen bir anahtar Mac'i uyanık tutmasın).
    var showsCaffeinateToggle: Bool = true {
        didSet {
            if !showsCaffeinateToggle { Caffeinate.shared.setOn(false) }
            save()
        }
    }

    // MARK: - Kalıcılık

    /// Diske yazılan biçim. Yeni ayarlar eklendikçe buraya opsiyonel alan olarak eklenir.
    private struct Stored: Codable {
        var filesFolderPath: String?
        var favoriteFolderPaths: [String]?
        var panelSizes: [String: PanelSize]?
        var clipboardWordLimit: Int?
        var translationTargetLanguage: String?
        var aiProvider: String?
        var aiModel: String?
        var aiEffort: String?
        var aiGeminiModel: String?
        var musicShowsLyrics: Bool?
        var spotifyClientID: String?
        var showsCaffeinateToggle: Bool?
    }

    @ObservationIgnored
    private let fileURL = AppSupport.directory.appending(path: "settings.json")

    private init() {
        if let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            filesFolderPath = stored.filesFolderPath
            favoriteFolderPaths = stored.favoriteFolderPaths ?? Self.defaultFavoritePaths
            panelSizes = stored.panelSizes ?? [:]
            clipboardWordLimit = stored.clipboardWordLimit ?? Self.defaultClipboardWordLimit
            translationTargetLanguage = stored.translationTargetLanguage ?? "tr"
            aiProvider = stored.aiProvider ?? "claude"
            aiModel = stored.aiModel ?? "sonnet"
            aiEffort = stored.aiEffort ?? "medium"
            aiGeminiModel = stored.aiGeminiModel ?? AntigravityCLI.defaultModel
            musicShowsLyrics = stored.musicShowsLyrics ?? false
            spotifyClientID = stored.spotifyClientID ?? ""
            showsCaffeinateToggle = stored.showsCaffeinateToggle ?? true
        }
    }

    private func save() {
        let stored = Stored(
            filesFolderPath: filesFolderPath,
            favoriteFolderPaths: favoriteFolderPaths,
            panelSizes: panelSizes,
            clipboardWordLimit: clipboardWordLimit,
            translationTargetLanguage: translationTargetLanguage,
            aiProvider: aiProvider,
            aiModel: aiModel,
            aiEffort: aiEffort,
            aiGeminiModel: aiGeminiModel,
            musicShowsLyrics: musicShowsLyrics,
            spotifyClientID: spotifyClientID,
            showsCaffeinateToggle: showsCaffeinateToggle
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(stored) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
