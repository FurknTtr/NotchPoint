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

        var title: String {
            switch self {
            case .spotify: "Spotify"
            case .appleMusic: "Müzik"
            }
        }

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
    /// Şarkı süresi (saniye; bilinmiyorsa 0).
    private(set) var duration: Double = 0
    /// Kullanıcı Otomasyon iznini vermediyse kontroller çalışmaz; sekmede bilgi gösterilir.
    private(set) var isAutomationDenied = false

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
    private var observers: [NSObjectProtocol] = []

    private init() {}

    func start() {
        guard observers.isEmpty else { return }
        let center = DistributedNotificationCenter.default()
        let names = [SpotifyController.notificationName, AppleMusicController.notificationName]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let info = notification.userInfo ?? [:]
                MainActor.assumeIsolated {
                    let update = name == SpotifyController.notificationName
                        ? SpotifyController.parse(info)
                        : AppleMusicController.parse(info)
                    self?.handle(update)
                }
            })
        }
        refresh()
    }

    /// Açılışta anlık durumu sorar (sadece açık olan uygulamalara; Spotify önce).
    func refresh() {
        let updates = [SpotifyController.fetchState(), AppleMusicController.fetchState()].compactMap { $0 }
        updateAutomationStatus()
        if let playing = updates.first(where: { $0.state == .playing }) ?? updates.first(where: { $0.state == .paused }) {
            apply(playing)
        }
    }

    // MARK: - Kontroller

    func playPause() {
        switch source {
        case .spotify: SpotifyController.playPause()
        case .appleMusic: AppleMusicController.playPause()
        case nil: return
        }
        updateAutomationStatus()
    }

    func next() {
        switch source {
        case .spotify: SpotifyController.next()
        case .appleMusic: AppleMusicController.next()
        case nil: return
        }
        updateAutomationStatus()
    }

    func previous() {
        switch source {
        case .spotify: SpotifyController.previous()
        case .appleMusic: AppleMusicController.previous()
        case nil: return
        }
        updateAutomationStatus()
    }

    // MARK: - Konum

    /// Verilen andaki tahmini konum (saniye).
    func position(at date: Date) -> Double {
        let elapsed = isPlaying ? date.timeIntervalSince(positionDate) : 0
        let position = positionBase + elapsed
        return duration > 0 ? min(position, duration) : position
    }

    /// Konumu uygulamadan yeniden okur (ileri/geri sarmayı yakalamak için).
    func syncPosition() {
        let position: Double? = switch source {
        case .spotify: SpotifyController.fetchPosition()
        case .appleMusic: AppleMusicController.fetchPosition()
        case nil: nil
        }
        if let position { setPosition(position) }
    }

    /// Şarkıda verilen saniyeye atlar (söze tıklanınca). Yeni konum bilindiği için uygulamaya
    /// ayrıca sorulmaz.
    func seek(to seconds: Double) {
        switch source {
        case .spotify: SpotifyController.seek(to: seconds)
        case .appleMusic: AppleMusicController.seek(to: seconds)
        case nil: return
        }
        updateAutomationStatus()
        if !isAutomationDenied { setPosition(seconds) }
    }

    private func setPosition(_ position: Double) {
        positionBase = position
        positionDate = .now
        positionRevision &+= 1
    }

    // MARK: - Durum

    private func handle(_ update: Update) {
        if update.state == .playing || update.source == source || source == nil {
            apply(update)
        }
        // Gösterilen durdu/duraklarsa ve öbür uygulama çalıyorsa ona geç.
        if update.source == source, update.state != .playing, let other = otherPlayingUpdate(than: update.source) {
            apply(other)
        }
    }

    private func otherPlayingUpdate(than source: Source) -> Update? {
        let other = source == .spotify ? AppleMusicController.fetchState() : SpotifyController.fetchState()
        return other?.state == .playing ? other : nil
    }

    private func apply(_ update: Update) {
        let trackChanged = update.source != source || update.trackID != trackID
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
            }
        }
        trackID = update.trackID
        if trackChanged, update.state != .stopped { loadArtwork(for: update.source) }
    }

    private func loadArtwork(for source: Source) {
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            let data: Data? = switch source {
            case .spotify: await SpotifyController.fetchArtwork()
            case .appleMusic: AppleMusicController.fetchArtwork()
            }
            var thumbnail: CGImage?
            if let data { thumbnail = await Self.downsample(data) }
            guard !Task.isCancelled, let self, self.source == source else { return }
            let image = thumbnail.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
            withAnimation(.snappy) { self.artwork = image }
        }
    }

    /// Kapak en büyük 120 pt (Retina'da 240 px) gösterildiği için 300 px'e küçültülür; orijinali
    /// (Müzik'te 3000 px olabilir, açılmış hali ~36 MB) bellekte tutulmaz. Görünüm değişmez.
    /// ImageIO resmi doğrudan küçük boyutta açar; büyük hali hiç oluşturulmaz.
    @concurrent
    private nonisolated static func downsample(_ data: Data) async -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 300,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private func updateAutomationStatus() {
        isAutomationDenied = AppleScriptRunner.lastFailure == .notAuthorized
    }
}
