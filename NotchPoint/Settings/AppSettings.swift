//
//  AppSettings.swift
//  NotchPoint
//

import AppKit

/// Uygulama ayarları. Her değişiklikte `settings.json` dosyasına yazılır.
@Observable
final class AppSettings {
    static let shared = AppSettings()

    /// Uygulamanın dili. Seçilmediyse (`chosenLanguage == nil`) sistemin dili; sistem değişirse o da değişir.
    var language: AppLanguage {
        get { chosenLanguage ?? .system }
        set { chosenLanguage = newValue }
    }

    private var chosenLanguage: AppLanguage? = nil {
        didSet {
            AppLanguage.current = language
            // macOS'a ait yerler (dosya seçme penceresi, izin soruları) sonraki açılışta bu dile geçer.
            UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages")
            save()
        }
    }

    /// Dosyalar sekmesindeki Klasörler listesinin favorileri, eklenme sırasıyla.
    var favoriteFolderPaths: [String] = AppSettings.defaultFavoritePaths {
        didSet { save() }
    }

    var favoriteFolderURLs: [URL] {
        favoriteFolderPaths.map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    /// İlk açılışta favoriler boş kalmasın diye: ev klasörü, Masaüstü, İndirilenler (Belgeler kullanıcı isterse eklenir).
    /// Klasörü listede göstermek izin istemez; Masaüstü / İndirilenler'in içi ilk açılınca macOS kendisi sorar.
    static var defaultFavoritePaths: [String] {
        [FileLocations.home, FileLocations.desktop, FileLocations.downloads]
            .map(\.normalizedPath)
    }

    /// Sekme başına panel boyutu (NotchTab.rawValue → boyut).
    /// Seçilmemişse hepsi Orta (ilk kullanıcıda panel ekranı kaplamasın).
    var panelSizes: [String: PanelSize] = [:] {
        didSet { save() }
    }

    func panelSize(for tab: NotchTab) -> PanelSize {
        panelSizes[tab.rawValue] ?? .medium
    }

    func setPanelSize(_ size: PanelSize, for tab: NotchTab) {
        panelSizes[tab.rawValue] = size
    }

    /// Pano: bu kelime sayısını geçen metinler ayrıca dosya olarak da kaydedilir (sürüklenebilir).
    var clipboardWordLimit: Int = AppSettings.defaultClipboardWordLimit {
        didSet { save() }
    }

    static let defaultClipboardWordLimit = 150

    /// İmleç gelince Pano'dan açılması için 10 dakika içinde kaç kopyalama gerekir (0: hiç, 1: her kopyalamada).
    /// Tek kopyalama genelde hemen yapıştırılır; Pano asıl birden çok kopyalamada gerekir.
    var clipboardOpenCopies: Int = AppSettings.defaultClipboardOpenCopies {
        didSet { save() }
    }

    static let defaultClipboardOpenCopies = 2

    /// İmleç gelince sekmeden açılma (panel kapalıyken olan son olaya göre, `LatestEvent`); Pano'nunki yukarıda.
    /// Dosyalar: yeni indirme ya da ekran görüntüsü/kaydı. AI: ajan bildirimi. Müzik: medya tuşuyla şarkı değişimi.
    var filesOpensOnEvents: Bool = true {
        didSet { save() }
    }

    var aiOpensOnNotice: Bool = true {
        didSet { save() }
    }

    var musicOpensOnMediaKeys: Bool = true {
        didSet { save() }
    }

    /// Pano çevirisinin varsayılan hedef dili (BCP-47, ör. "tr").
    /// Metin zaten bu dildeyse İngilizceye (hedef İngilizceyse Türkçeye) çevrilir.
    /// Ayar hiç kaydedilmemişse (ilk açılış) sistemin dili.
    var translationTargetLanguage: String = AppLanguage.system.rawValue {
        didSet { save() }
    }

    /// Müzik sekmesinde sözler açık mı (sekmedeki "Sözler" baloncuğu; son seçim hatırlanır).
    var musicShowsLyrics: Bool = false {
        didSet { save() }
    }

    /// Müzik çalarken hareketli görünüm: Müzik sekmesinin arkasındaki ışık kayar, Müzik düğmesinin çevresi titreşir.
    /// Kapalıyken ikisi de sabit (kapalı çentikteki çubuklar yine zıplar). Hiç seçilmediyse macOS'un
    /// "Hareketi azalt" erişilebilirlik ayarına uyar.
    var musicMotion: Bool {
        get { chosenMusicMotion ?? !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        set { chosenMusicMotion = newValue }
    }

    private var chosenMusicMotion: Bool? = nil {
        didSet { save() }
    }

    /// Hareketli görünümde ışığın hızı. Dinamik: zamanlı sözlere göre (`MusicTempo`).
    var musicMotionSpeed: MusicMotionSpeed = .dynamic {
        didSet { save() }
    }

    /// Şarkı çalarken kapak renginde arka plan diğer sekmelerde de görünsün mü (Müzik'tekinden soluk).
    var musicBackdropEverywhere: Bool = true {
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

    /// Ajan başına çentik ışığı rengi ("#RRGGBB"), anahtar `CodingAgent.rawValue`. Boşsa marka rengi kullanılır.
    var agentGlowColors: [String: String] = [:] {
        didSet { save() }
    }

    /// Kullanıcı hook'ları Codex'te onaylamış: onay kaydı görüldü (`CodexBridge.isApproved`) ya da Codex'ten bir olay
    /// geldi. O zamana kadar Ayarlar'da hatırlatılır.
    var codexHooksConfirmed: Bool = false {
        didSet { save() }
    }

    /// İğneler doluyken çıkan uyarıda "Bir daha gösterme" seçildi (`PinLimitNotice`).
    var skipsPinLimitNotice: Bool = false {
        didSet { save() }
    }

    /// AI sekmesinde seçili kart filtreleri (`CardFilter`); son seçim hatırlanır.
    var aiFilterProgress: String? = nil {
        didSet { save() }
    }
    var aiFilterAgent: String? = nil {
        didSet { save() }
    }

    // MARK: - Kalıcılık

    /// Diske yazılan biçim. Yeni ayarlar eklendikçe buraya opsiyonel alan olarak eklenir.
    private struct Stored: Codable {
        var favoriteFolderPaths: [String]?
        var panelSizes: [String: PanelSize]?
        var clipboardWordLimit: Int?
        var clipboardOpenCopies: Int?
        var filesOpensOnEvents: Bool?
        var aiOpensOnNotice: Bool?
        var musicOpensOnMediaKeys: Bool?
        var translationTargetLanguage: String?
        var musicShowsLyrics: Bool?
        var musicMotion: Bool?
        var musicBackdropEverywhere: Bool?
        var musicMotionSpeed: MusicMotionSpeed?
        var spotifyClientID: String?
        var showsCaffeinateToggle: Bool?
        var agentGlowColors: [String: String]?
        var codexHooksConfirmed: Bool?
        var skipsPinLimitNotice: Bool?
        var aiFilterProgress: String?
        var aiFilterAgent: String?
        var language: AppLanguage?
    }

    @ObservationIgnored
    private let fileURL = AppSupport.directory.appending(path: "settings.json")

    private init() {
        if let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            favoriteFolderPaths = stored.favoriteFolderPaths ?? Self.defaultFavoritePaths
            panelSizes = stored.panelSizes ?? [:]
            clipboardWordLimit = stored.clipboardWordLimit ?? Self.defaultClipboardWordLimit
            clipboardOpenCopies = stored.clipboardOpenCopies ?? Self.defaultClipboardOpenCopies
            filesOpensOnEvents = stored.filesOpensOnEvents ?? true
            aiOpensOnNotice = stored.aiOpensOnNotice ?? true
            musicOpensOnMediaKeys = stored.musicOpensOnMediaKeys ?? true
            translationTargetLanguage = stored.translationTargetLanguage ?? AppLanguage.system.rawValue
            musicShowsLyrics = stored.musicShowsLyrics ?? false
            chosenMusicMotion = stored.musicMotion
            musicBackdropEverywhere = stored.musicBackdropEverywhere ?? true
            musicMotionSpeed = stored.musicMotionSpeed ?? .dynamic
            spotifyClientID = stored.spotifyClientID ?? ""
            showsCaffeinateToggle = stored.showsCaffeinateToggle ?? true
            agentGlowColors = stored.agentGlowColors ?? [:]
            codexHooksConfirmed = stored.codexHooksConfirmed ?? false
            skipsPinLimitNotice = stored.skipsPinLimitNotice ?? false
            aiFilterProgress = stored.aiFilterProgress
            aiFilterAgent = stored.aiFilterAgent
            chosenLanguage = stored.language
        }
        AppLanguage.current = language
    }

    private func save() {
        let stored = Stored(
            favoriteFolderPaths: favoriteFolderPaths,
            panelSizes: panelSizes,
            clipboardWordLimit: clipboardWordLimit,
            clipboardOpenCopies: clipboardOpenCopies,
            filesOpensOnEvents: filesOpensOnEvents,
            aiOpensOnNotice: aiOpensOnNotice,
            musicOpensOnMediaKeys: musicOpensOnMediaKeys,
            translationTargetLanguage: translationTargetLanguage,
            musicShowsLyrics: musicShowsLyrics,
            musicMotion: chosenMusicMotion,
            musicBackdropEverywhere: musicBackdropEverywhere,
            musicMotionSpeed: musicMotionSpeed,
            spotifyClientID: spotifyClientID,
            showsCaffeinateToggle: showsCaffeinateToggle,
            agentGlowColors: agentGlowColors,
            codexHooksConfirmed: codexHooksConfirmed,
            skipsPinLimitNotice: skipsPinLimitNotice,
            aiFilterProgress: aiFilterProgress,
            aiFilterAgent: aiFilterAgent,
            language: chosenLanguage
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(stored) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
