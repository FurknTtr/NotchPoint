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

    struct Cover {
        let image: NSImage
        /// Kapağın canlı rengi (Müzik sekmesinin arka planı).
        let tint: ArtworkColor.RGB?
        /// Kapağın ikinci, belirgin farklı rengi (arka plandaki soluk ışık); tek renkli kapakta `nil`.
        let accent: ArtworkColor.RGB?
    }

    struct Song {
        var title = ""
        var artist = ""
        var album = ""
        /// Şarkı değişince değişir (sözler buna göre yüklenir).
        var trackID: String?
        /// Saniye; bilinmiyorsa 0.
        var duration: Double = 0
        var cover: Cover?
    }

    /// Apple Music'te bitip arkasından bir şey gelmeyen son şarkı.
    struct Finished {
        let song: Song
        /// "Tekrar çal" için: çaldığı liste ve aramadan açıldıysa katalog numarası.
        let place: AppleMusicController.Place?
        let songID: String?
    }

    private(set) var source: Source?
    /// Müzik açık kaldığı sürece Müzik sekmesinde soluk durur; yeni şarkı başlayınca ya da Müzik kapanınca silinir.
    private(set) var finished: Finished?
    /// Uygulamanın bildirdiği gerçek şarkı ve durum.
    private(set) var settled = Song()
    private var settledState: State = .stopped
    /// Aramadan basılan, Müzik'in henüz bildirmediği şarkı: her şeyiyle birlikte `settled`'ın önünde gösterilir.
    /// Yalnızca Apple Music'te.
    private var preview: Song?
    /// Art arda basılanların adları: öncekinin geç gelen bildirimi son basılanı ekrandan kaldırmasın.
    @ObservationIgnored private var previewTitles: [String] = []

    private var shown: Song { preview ?? settled }
    var isPreviewing: Bool { preview != nil }
    var state: State { preview == nil ? settledState : .playing }
    var title: String { shown.title }
    var artist: String { shown.artist }
    var album: String { shown.album }
    var trackID: String? { shown.trackID }
    var duration: Double { shown.duration }
    var artwork: NSImage? { shown.cover?.image }
    var artworkTint: ArtworkColor.RGB? { shown.cover?.tint }
    var artworkAccent: ArtworkColor.RGB? { shown.cover?.accent }
    /// Kullanıcı Otomasyon iznini vermediyse kontroller çalışmaz; sekmede bilgi gösterilir.
    private(set) var isAutomationDenied = false
    /// Otomasyon izni henüz sorulmadı: Müzik sekmesi açılınca sorulur (`requestAutomationPermission`).
    private(set) var needsAutomationPermission = false
    /// İzin bekleyen / reddedilen uygulamanın görünen adı (Spotify, Müzik).
    private(set) var automationAppName = "Spotify"
    @ObservationIgnored private var automationApp: String?

    var isPlaying: Bool { state == .playing }
    var hasTrack: Bool { source != nil && state != .stopped && !title.isEmpty }

    /// Konum sayacı: son okunan konum + o andan beri geçen süre (çalıyorsa).
    /// Uygulamaya sürekli sorulmaz; bildirimlerde ve sözler açıkken arada bir eşitlenir.
    @ObservationIgnored private var positionBase: Double = 0
    @ObservationIgnored private var positionDate = Date.now
    /// Konum her yeniden okunduğunda (veya söze tıklanıp atlandığında) artar; duraklatılmışken
    /// sayaç durduğu için söz görünümü atlamayı bununla fark eder.
    private(set) var positionRevision = 0
    private var artworkTask: Task<Void, Never>?
    /// Basınca gösterilen kapak; Müzik şarkının kapağını veremezse ekranda bu kalır.
    @ObservationIgnored private var previewCover: Cover?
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
                withAnimation(.snappy) { self?.finished = nil }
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
        // Basılan şarkı henüz başlamadı.
        preview == nil ? settledPosition(at: date) : 0
    }

    private func settledPosition(at date: Date) -> Double {
        let elapsed = settledState == .playing && !isWaitingForSound ? date.timeIntervalSince(positionDate) : 0
        let position = positionBase + elapsed
        return settled.duration > 0 ? min(position, settled.duration) : position
    }

    /// Konumu uygulamadan yeniden okur (ileri/geri sarmayı yakalamak için).
    func syncPosition() {
        guard let source, appleMusicStartTask == nil, preview == nil else { return }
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
        guard let source, preview == nil else { return }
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
        settlePreview(update, isLoading: isLoading)
        let isNewSong = update.state == .playing && (isLoading || (source == .appleMusic && settled.trackID != update.trackID))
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
                  source == .appleMusic, settled.trackID == update.trackID else { return }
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
        let song = settled.trackID
        appleMusicStartTask = Task {
            var position: Double?
            for seconds in [1.5, 1, 1, 2, 3] {
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled else { return }
                position = await AppleMusicController.fetchPosition()
                guard !Task.isCancelled else { return }
                guard position == 0 else { break }
            }
            let isSameSong = source == .appleMusic && settled.trackID == song
            let current = settledPosition(at: .now)
            cancelAppleMusicStart()
            if isSameSong { setPosition(position ?? current) }
        }
    }

    private func cancelAppleMusicStart() {
        appleMusicStartTask?.cancel()
        appleMusicStartTask = nil
        isWaitingForSound = false
    }

    // MARK: - Basılan şarkı

    /// Aramadan basılan şarkıyı Müzik'i beklemeden gösterir. `pressedOver`: basıldığı andaki gerçek şarkı; kapak
    /// hazırlanırken değiştiyse gerçek olan kalır.
    func show(_ song: Song, pressedOver: String?) {
        guard source == .appleMusic, settled.trackID == pressedOver else { return }
        previewTitles.append(song.title)
        withAnimation(.snappy) { preview = song }
        previewDidChange()
    }

    /// Büyük kapak indi: aynı şarkının küçüğünün yerine geçer.
    func sharpenPreview(_ cover: Cover, of trackID: String?) {
        guard preview?.trackID == trackID else { return }
        withAnimation(.snappy) { preview?.cover = cover }
    }

    /// Şarkı çalmadı: altındaki gerçek durum yeniden görünür.
    func endPreview() {
        guard preview != nil else { return }
        previewTitles = []
        withAnimation(.snappy) { preview = nil }
        previewDidChange()
    }

    private func previewDidChange() {
        positionRevision &+= 1
        MusicTempo.shared.trackDidChange()
        ArtistProfile.shared.trackDidChange()
    }

    /// Müzik bir şarkı bildirdi: beklenense yerini ona bırakır, eski ya da önceki basılanın geç haberiyse önde kalır,
    /// başka bir şarkıysa (kişi Müzik'ten açmış) gerçek olan kazanır.
    private func settlePreview(_ update: Update, isLoading: Bool) {
        guard let preview, let name = update.title, !name.isEmpty else { return }
        let isOldSong = !isLoading && Self.isSame(name, settled.title)
        if Self.isSame(name, preview.title), !isOldSong {
            // Gerçek kapak 0,03–0,16 sn sonra geliyor (ölçüldü); o arada eski şarkınınki görünmesin.
            previewCover = preview.cover
            settled.cover = preview.cover
            if settled.trackID != update.trackID { AppleMusicFeatures.shared.forgetFavorite() }
        } else if isOldSong || previewTitles.contains(where: { Self.isSame(name, $0) }) {
            return
        }
        previewTitles = []
        self.preview = nil
    }

    nonisolated static func isSame(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    // MARK: - Uygulama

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
                      self.source == stopped, settledState != .playing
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
        let trackChanged = update.source != source || update.trackID != settled.trackID
        if trackChanged { cancelAppleMusicStart() }
        // Spotify çalmaya başladıysa basılan şarkı önde kalmaz.
        if update.source == .spotify { endPreview() }
        // Konum, durum değişmeden önce sabitlenir (duraklarken geçen süre eklenmesin).
        if let position = update.position {
            setPosition(position)
        } else if trackChanged {
            setPosition(0)
        } else {
            setPosition(settledPosition(at: .now))
        }
        if let duration = update.duration, duration > 0 { settled.duration = duration }
        let last = finishedSong(by: update)
        withAnimation(.snappy) {
            if update.state != .stopped { finished = nil } else if let last { finished = last }
            source = update.source
            settledState = update.state
            // Duraklatma bildirimlerinde bilgiler bazen eksik gelir; eskisini koru.
            if let title = update.title, !title.isEmpty { settled.title = title }
            if let artist = update.artist { settled.artist = artist }
            if let album = update.album { settled.album = album }
            if update.state == .stopped {
                settled.title = ""
                settled.artist = ""
                settled.album = ""
                settled.cover = nil
            }
        }
        settled.trackID = update.trackID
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

    private func finishedSong(by update: Update) -> Finished? {
        guard update.state == .stopped, update.source == .appleMusic, source == .appleMusic, !settled.title.isEmpty,
              AppleScriptRunner.isRunning(AppleMusicController.bundleID) else { return nil }
        return Finished(song: settled, place: AppleMusicController.startedPlace(AppleMusicFeatures.shared.place),
                        songID: AppleMusicSearch.shared.songID(of: settled.trackID))
    }

    private func loadArtwork(for source: Source) {
        artworkTask?.cancel()
        let (title, artist, album) = (settled.title, settled.artist, settled.album)
        let known = previewCover
        previewCover = nil
        artworkTask = Task { [weak self] in
            var data: Data?
            switch source {
            case .spotify:
                data = await SpotifyController.fetchArtwork()
            case .appleMusic:
                data = await AppleMusicController.fetchArtwork()
                // Müzik akan bazı şarkılarda kapağı hiç vermiyor (beklemek işe yaramıyor, ölçüldü);
                // o zaman iTunes aramasından bulunur.
                if data == nil, known == nil, !Task.isCancelled {
                    data = await AppleMusicController.searchArtwork(title: title, artist: artist, album: album)
                }
            }
            var cover = known
            if let data, let loaded = await Self.cover(from: data) { cover = loaded }
            guard !Task.isCancelled, let self, self.source == source else { return }
            withAnimation(.snappy) { self.settled.cover = cover }
        }
    }

    static func cover(from data: Data) async -> Cover? {
        guard let image = await downsample(data) else { return nil }
        let palette = await ArtworkColor.palette(from: image)
        return Cover(image: NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)),
                     tint: palette?.main, accent: palette?.second)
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
