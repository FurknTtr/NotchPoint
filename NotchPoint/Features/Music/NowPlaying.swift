//
//  NowPlaying.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Çalan şarkı. Spotify ve Müzik'in kendi "çalan değişti" bildirimlerini dinler (polling yok).
///
/// Hangisi gösterilir: çalmaya başlayan uygulama öne geçer. Gösterilen duraklarsa ve öbürü
/// çalıyorsa ona geçilir; ikisi de duraklamışsa son gösterilen kalır.
@Observable
final class NowPlaying {
    static let shared = NowPlaying()

    enum Source {
        case spotify, appleMusic

        var bundleID: String {
            switch self {
            case .spotify: SpotifyController.bundleID
            case .appleMusic: AppleMusicController.bundleID
            }
        }
    }

    enum State {
        case playing, paused, stopped

        init(rawState: String) {
            switch rawState.lowercased() {
            case "playing": self = .playing
            case "paused": self = .paused
            default: self = .stopped
            }
        }
    }

    /// Bir uygulamadan gelen anlık durum (bildirim veya AppleScript).
    struct Update {
        let source: Source
        let state: State
        var title: String?
        var artist: String?
        var album: String?
        var trackID: String?
        /// Saniye.
        var duration: Double?
        /// Şarkının kaçıncı saniyesinde (biliniyorsa).
        var position: Double?
    }

    private(set) var source: Source?
    private(set) var state: State = .stopped
    private(set) var title = ""
    private(set) var artist = ""
    private(set) var album = ""
    private(set) var artwork: NSImage?
    /// Kapağın canlı rengi (Müzik sekmesinin arka planı); kapak yoksa `nil`.
    private(set) var artworkTint: ArtworkColor.RGB?
    /// Kapağın ikinci, belirgin farklı rengi (arka plandaki soluk ışık); tek renkli kapakta `nil`.
    private(set) var artworkAccent: ArtworkColor.RGB?
    /// Şarkı süresi (saniye; bilinmiyorsa 0).
    private(set) var duration: Double = 0
    /// Kullanıcı Otomasyon iznini vermediyse kontroller çalışmaz; sekmede bilgi gösterilir.
    private(set) var isAutomationDenied = false
    /// Otomasyon izni henüz sorulmadı: Müzik sekmesi açılınca sorulur (`requestAutomationPermission`).
    private(set) var needsAutomationPermission = false
    /// İzin bekleyen / reddedilen uygulamanın görünen adı (Spotify, Müzik).
    private(set) var automationAppName = "Spotify"
    @ObservationIgnored private var automationApp: String?

    var isPlaying: Bool { state == .playing }
    var hasTrack: Bool { source != nil && state != .stopped && !title.isEmpty }

    /// Şarkı değişince değişir (sözler buna göre yüklenir).
    private(set) var trackID: String?

    /// Konum sayacı: son okunan konum + o andan beri geçen süre (çalıyorsa).
    /// Uygulamaya sürekli sorulmaz; bildirimlerde ve sözler açıkken arada bir eşitlenir.
    @ObservationIgnored private var positionBase: Double = 0
    @ObservationIgnored private var positionDate = Date.now
    /// Konum her yeniden okunduğunda (veya söze tıklanıp atlandığında) artar; duraklatılmışken
    /// sayaç durduğu için söz görünümü atlamayı bununla fark eder.
    private(set) var positionRevision = 0
    private var artworkTask: Task<Void, Never>?
    /// Müzik'in "durdu" bildirimi; arkasından yeni şarkı gelmezse uygulanır.
    @ObservationIgnored private var appleMusicStopTask: Task<Void, Never>?
    /// Müzik yeni şarkıyı yüklüyor ("durdu" ya da adsız "çalıyor" dedi, adını henüz vermedi).
    @ObservationIgnored private var isAppleMusicLoading = false
    /// Yeni başlayan şarkının yerini bir kez soran iş; sürerken başka soru sorulmaz.
    @ObservationIgnored private var appleMusicStartTask: Task<Void, Never>?
    /// Şarkı göründü ama sesi henüz gelmedi: konum 0'da bekler, sözler erken akmaz.
    @ObservationIgnored private var isWaitingForSound = false
    private var observers: [NSObjectProtocol] = []

    /// Şarkıyı / çalmayı medya tuşlarıyla (F7 / F8 / F9) sen değiştirince (çentik Müzik'ten açılsın diye).
    @ObservationIgnored var onUserChange: (() -> Void)?

    private init() {}

    func start() {
        guard observers.isEmpty else { return }
        MediaKeys.shared.start()
        let center = DistributedNotificationCenter.default()
        let names = [SpotifyController.notificationName, AppleMusicController.notificationName]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let info = notification.userInfo ?? [:]
                MainActor.assumeIsolated {
                    // Tuştan sonra Spotify 0,1–0,3 sn'de haber veriyor (ölçüldü); Müzik için pay bırakıldı.
                    if MediaKeys.shared.wasPressed(within: 1) { self?.onUserChange?() }
                    if name == SpotifyController.notificationName {
                        // Spotify konumu bildirimle verir; hemen işlenir (sıra korunur).
                        self?.handle(SpotifyController.parse(info))
                    } else {
                        // Müzik konumu vermez; arka planda ayrıca sorulur.
                        self?.receiveAppleMusic(AppleMusicController.parse(info))
                    }
                }
            })
        }
        // Müzik kapanınca son şarkı ekranda kalmasın (kapanırken haber verip vermediği bilinmiyor).
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard app?.bundleIdentifier == AppleMusicController.bundleID else { return }
                self?.receiveAppleMusic(Update(source: .appleMusic, state: .stopped))
            }
        })
        Task { await refresh() }
    }

    /// Açılışta anlık durumu sorar (sadece açık olan uygulamalara; Spotify önce).
    func refresh() async {
        let updates = [await SpotifyController.fetchState(), await AppleMusicController.fetchState()].compactMap { $0 }
        updateAutomationStatus()
        if let playing = updates.first(where: { $0.state == .playing }) ?? updates.first(where: { $0.state == .paused }) {
            apply(playing)
        }
    }

    // MARK: - Kontroller

    // Komutlar arka plandaki AppleScript kuyruğuna gider; düğme hemen döner, arayüz beklemez.

    func playPause() {
        send(spotify: SpotifyController.playPause, appleMusic: AppleMusicController.playPause)
    }

    func next() {
        send(spotify: SpotifyController.next, appleMusic: AppleMusicController.next)
    }

    func previous() {
        send(spotify: SpotifyController.previous, appleMusic: AppleMusicController.previous)
    }

    private func send(spotify: @escaping () async -> Void, appleMusic: @escaping () async -> Void) {
        guard let source else { return }
        Task {
            switch source {
            case .spotify: await spotify()
            case .appleMusic: await appleMusic()
            }
            updateAutomationStatus()
        }
    }

    // MARK: - Konum

    /// Verilen andaki tahmini konum (saniye).
    func position(at date: Date) -> Double {
        let elapsed = isPlaying && !isWaitingForSound ? date.timeIntervalSince(positionDate) : 0
        let position = positionBase + elapsed
        return duration > 0 ? min(position, duration) : position
    }

    /// Konumu uygulamadan yeniden okur (ileri/geri sarmayı yakalamak için).
    func syncPosition() {
        guard let source, appleMusicStartTask == nil else { return }
        Task {
            let position: Double? = switch source {
            case .spotify: await SpotifyController.fetchPosition()
            case .appleMusic: await AppleMusicController.fetchPosition()
            }
            // Bu arada başka uygulamaya geçildiyse eski uygulamanın konumu yazılmaz.
            if let position, self.source == source { setPosition(position) }
        }
    }

    /// Şarkıda verilen saniyeye atlar (söze tıklanınca). Yeni konum bilindiği için uygulamaya
    /// ayrıca sorulmaz.
    func seek(to seconds: Double) {
        guard let source else { return }
        cancelAppleMusicStart()
        Task {
            switch source {
            case .spotify: await SpotifyController.seek(to: seconds)
            case .appleMusic: await AppleMusicController.seek(to: seconds)
            }
            updateAutomationStatus()
            if !isAutomationDenied { setPosition(seconds) }
        }
    }

    private func setPosition(_ position: Double) {
        positionBase = position
        positionDate = .now
        positionRevision &+= 1
    }

    // MARK: - Durum

    /// Listeden ya da aramadan şarkı seçilince Müzik önce "durdu", sonra adsız "çalıyor" diyor; yeni şarkının adı
    /// 0,04–0,5 sn sonra geliyor (ölçüldü). Hemen uygulanınca sekme o arada boş ekrana dönüp kararıyordu: durma 1 sn
    /// bekletilir, adsız bildirim atlanır.
    private func receiveAppleMusic(_ update: Update) {
        if update.state == .playing, update.title?.isEmpty != false {
            isAppleMusicLoading = true
            return
        }
        appleMusicStopTask?.cancel()
        appleMusicStopTask = nil
        if update.state == .stopped {
            isAppleMusicLoading = true
            appleMusicStopTask = Task {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                handle(update)
            }
            return
        }
        let isLoading = isAppleMusicLoading
        isAppleMusicLoading = false
        let isNewSong = update.state == .playing && (isLoading || (source == .appleMusic && trackID != update.trackID))
        // Konumu sormak 0,2 sn sürebiliyor; durum beklemeden gösterilir, konum gelince düzelir.
        handle(update)
        if isNewSong {
            startAppleMusicSong(isLoading: isLoading)
            return
        }
        // Müzik yeni şarkının adını iki kez bildiriyor; ikincisi için ayrıca sorulmaz.
        if update.state == .playing, appleMusicStartTask != nil { return }
        // Ekranda Spotify varken Müzik'e sorulmaz.
        guard source == .appleMusic else { return }
        cancelAppleMusicStart()
        Task {
            guard let position = await AppleMusicController.fetchPosition(),
                  source == .appleMusic, trackID == update.trackID else { return }
            setPosition(position)
        }
    }

    /// Yeni şarkı sormadan 0'dan başlar. Seçilen şarkıda ses addan 0,5–2 sn sonra geliyor (ölçüldü), o arada konum
    /// bekletilir; sonraki / önceki şarkıda ses hemen sürdüğü için bekletilmez. Yeri arkada bir kez sorulur; ses hâlâ
    /// gelmediyse (konum 0) biraz sonra yeniden.
    private func startAppleMusicSong(isLoading: Bool) {
        cancelAppleMusicStart()
        guard source == .appleMusic else { return }
        setPosition(0)
        isWaitingForSound = isLoading
        let song = trackID
        appleMusicStartTask = Task {
            var position: Double?
            for seconds in [1.5, 1, 1, 2, 3] {
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled else { return }
                position = await AppleMusicController.fetchPosition()
                guard !Task.isCancelled else { return }
                guard position == 0 else { break }
            }
            let isSameSong = source == .appleMusic && trackID == song
            let current = self.position(at: .now)
            cancelAppleMusicStart()
            if isSameSong { setPosition(position ?? current) }
        }
    }

    private func cancelAppleMusicStart() {
        appleMusicStartTask?.cancel()
        appleMusicStartTask = nil
        isWaitingForSound = false
    }

    private func handle(_ update: Update) {
        if update.state == .playing || update.source == source || source == nil {
            apply(update)
        }
        // Gösterilen durdu/duraklarsa ve öbür uygulama çalıyorsa ona geç.
        if update.source == source, update.state != .playing {
            let stopped = update.source
            Task {
                guard let other = await otherPlayingUpdate(than: stopped),
                      // Bu arada durmuş olan yeniden çalmaya başladıysa geçilmez.
                      self.source == stopped, state != .playing
                else { return }
                apply(other)
            }
        }
    }

    private func otherPlayingUpdate(than source: Source) async -> Update? {
        let other = source == .spotify ? await AppleMusicController.fetchState() : await SpotifyController.fetchState()
        return other?.state == .playing ? other : nil
    }

    private func apply(_ update: Update) {
        let trackChanged = update.source != source || update.trackID != trackID
        if trackChanged { cancelAppleMusicStart() }
        // Konum, durum değişmeden önce sabitlenir (duraklarken geçen süre eklenmesin).
        if let position = update.position {
            setPosition(position)
        } else if trackChanged {
            setPosition(0)
        } else {
            setPosition(position(at: .now))
        }
        if let duration = update.duration, duration > 0 { self.duration = duration }
        withAnimation(.snappy) {
            source = update.source
            state = update.state
            // Duraklatma bildirimlerinde bilgiler bazen eksik gelir; eskisini koru.
            if let title = update.title, !title.isEmpty { self.title = title }
            if let artist = update.artist { self.artist = artist }
            if let album = update.album { self.album = album }
            if update.state == .stopped {
                title = ""
                artist = ""
                album = ""
                artwork = nil
                artworkTint = nil
                artworkAccent = nil
            }
        }
        trackID = update.trackID
        if trackChanged, update.state != .stopped { loadArtwork(for: update.source) }
        // Spotify'a özel durum (beğenildi mi, karıştırma, sıra) yeni şarkıya göre yenilenir.
        if trackChanged, update.source == .spotify, update.state != .stopped {
            SpotifyFeatures.shared.trackDidChange(uri: update.trackID)
        }
        // Dinamik ışık hızı için sözler panel kapalıyken de yüklenir (sadece o seçiliyse).
        if trackChanged, update.state != .stopped {
            MusicTempo.shared.trackDidChange()
        }
        if trackChanged { ArtistProfile.shared.trackDidChange() }
        // Apple Music'te de karıştırma / tekrar / favori yeni şarkıya göre okunur.
        if trackChanged, update.source == .appleMusic, update.state != .stopped {
            AppleMusicFeatures.shared.trackDidChange()
        }
    }

    private func loadArtwork(for source: Source) {
        artworkTask?.cancel()
        let (title, artist, album) = (self.title, self.artist, self.album)
        artworkTask = Task { [weak self] in
            var data: Data?
            switch source {
            case .spotify:
                data = await SpotifyController.fetchArtwork()
            case .appleMusic:
                data = await AppleMusicController.fetchArtwork()
                // Müzik akan bazı şarkılarda kapağı hiç vermiyor (beklemek işe yaramıyor, ölçüldü);
                // o zaman iTunes aramasından bulunur.
                if data == nil, !Task.isCancelled {
                    data = await AppleMusicController.searchArtwork(title: title, artist: artist, album: album)
                }
            }
            var thumbnail: CGImage?
            if let data { thumbnail = await Self.downsample(data) }
            var palette: ArtworkColor.Palette?
            if let thumbnail { palette = await ArtworkColor.palette(from: thumbnail) }
            guard !Task.isCancelled, let self, self.source == source else { return }
            let image = thumbnail.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
            withAnimation(.snappy) {
                self.artwork = image
                self.artworkTint = palette?.main
                self.artworkAccent = palette?.second
            }
        }
    }

    /// Kapak en büyük 120 pt (Retina'da 240 px) gösterildiği için 300 px'e küçültülür; orijinali
    /// (Müzik'te 3000 px olabilir, açılmış hali ~36 MB) bellekte tutulmaz. Görünüm değişmez.
    /// ImageIO resmi doğrudan küçük boyutta açar; büyük hali hiç oluşturulmaz.
    @concurrent
    private nonisolated static func downsample(_ data: Data) async -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // Yatay resimde (video karesi) kısa kenar 300 px kalsın; ortası kare kırpılıp gösteriliyor.
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = properties?[kCGImagePropertyPixelWidth] as? Double ?? 1
        let height = properties?[kCGImagePropertyPixelHeight] as? Double ?? 1
        let ratio = min(max(width, height) / max(min(width, height), 1), 3)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 300 * ratio,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private func updateAutomationStatus() {
        let failure = AppleScriptRunner.lastFailure
        isAutomationDenied = failure == .notAuthorized
        needsAutomationPermission = failure == .needsPermission
        if isAutomationDenied || needsAutomationPermission, let app = AppleScriptRunner.lastFailureApp {
            automationApp = app
            automationAppName = app == "Music" ? loc("Müzik") : app
        }
    }

    /// İzin penceresini açar (cevap gelene kadar bekler), sonra durumu yeniden okur.
    func requestAutomationPermission() async {
        guard needsAutomationPermission, let app = automationApp else { return }
        _ = await AppleScriptRunner.requestPermission(app: app)
        await refresh()
    }

    /// Reddedildiyse izin sadece Sistem Ayarları'ndan geri açılabilir (macOS bir daha sormaz).
    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }
}
