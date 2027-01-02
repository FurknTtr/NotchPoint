//
//  AppleMusicFeatures.swift
//  NotchPoint
//

import AppKit

/// Müzik sekmesinde Apple Music çalarken karıştırma, tekrarla ve favori düğmeleri.
/// Hepsi AppleScript ile; Spotify'daki gibi bağlantı / anahtar gerekmez.
///
/// Müzik bu modlar değişince haber vermiyor; şarkı değişince, Müzik paneli açılınca ve
/// Müzik uygulamasının penceresinden çıkınca yeniden okunur (sürekli sorgulama yok).
@Observable
final class AppleMusicFeatures {
    static let shared = AppleMusicFeatures()

    /// `nil`: Müzik kapalı / bilinmiyor.
    private(set) var isShuffling: Bool?
    private(set) var repeatMode: MusicRepeatMode?
    /// `nil`: çalan şarkı favorilenemiyor veya bilinmiyor.
    private(set) var isFavorite: Bool?
    /// Çalan şarkının listesi ve oradaki kimliği ("Tekrar çal" için); bilinmiyorsa `nil`.
    @ObservationIgnored private(set) var place: AppleMusicController.Place?

    private enum Mode { case shuffle, repeatMode, favorite }

    /// Basılan düğmenin Müzik'te yerleşmesini bekleyen işler; sürerken okunan eski değer o düğmeyi değiştirmez.
    @ObservationIgnored private var confirmTasks: [Mode: Task<Void, Never>] = [:]

    private init() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard app?.bundleIdentifier == AppleMusicController.bundleID,
                      NowPlaying.shared.source == .appleMusic
                else { return }
                self?.refresh()
            }
        }
    }

    /// NowPlaying çağırır: Müzik'te şarkı değişti (favori şarkıya göre değişir). Yeni değer 0,1–0,3 sn sonra geliyor
    /// (ölçüldü); yıldız o arada kaybolup geri gelmesin diye eskisi durur.
    func trackDidChange() {
        confirmTasks.removeValue(forKey: .favorite)?.cancel()
        place = nil
        refresh(isNewTrack: true)
    }

    /// Basılan şarkı Müzik'te başladı: eski şarkının yıldızı yenisinde bir an bile görünmesin.
    func forgetFavorite() { isFavorite = nil }

    /// Müzik paneli açıldı.
    func panelDidAppear() {
        guard NowPlaying.shared.source == .appleMusic else { return }
        refresh()
    }

    func refresh(isNewTrack: Bool = false) {
        let trackID = NowPlaying.shared.trackID
        Task {
            let modes = await AppleMusicController.fetchPlaybackModes()
            // Müzik o an cevap veremediyse düğmeler kaybolmaz; yalnızca eski şarkının yıldızı kalmaz.
            if let modes {
                if confirmTasks[.shuffle] == nil { isShuffling = modes.isShuffling }
                if confirmTasks[.repeatMode] == nil { repeatMode = modes.repeatMode }
                if let place = modes.place, trackID == NowPlaying.shared.trackID { self.place = place }
            }
            guard modes != nil || isNewTrack, confirmTasks[.favorite] == nil, trackID == NowPlaying.shared.trackID else { return }
            isFavorite = modes?.isFavorite
        }
    }

    // MARK: - Düğmeler

    func toggleShuffle() {
        guard let isShuffling else { return }
        set(.shuffle, \.isShuffling, to: !isShuffling) { $0.isShuffling } command: {
            await AppleMusicController.setShuffling(!isShuffling)
        }
    }

    /// Müzik'teki sıra: kapalı → tümünü tekrarla → bu şarkıyı tekrarla → kapalı.
    func cycleRepeatMode() {
        guard let current = repeatMode else { return }
        let next: MusicRepeatMode = switch current {
        case .off: .context
        case .context: .track
        case .track: .off
        }
        set(.repeatMode, \.repeatMode, to: next) { $0.repeatMode } command: { await AppleMusicController.setRepeatMode(next) }
    }

    func toggleFavorite() {
        guard let isFavorite else { return }
        set(.favorite, \.isFavorite, to: !isFavorite) { $0.isFavorite } command: {
            await AppleMusicController.setFavorite(!isFavorite)
        }
    }

    /// Düğme anında değişir, sonra Müzik'in gerçek değeri okunur. Hemen inanılmaz: akan şarkıda Müzik favoriyi önce
    /// buluta yazıyor, bitene kadar (5–6 sn, ölçüldü) eski değeri söylüyor ve dolan yıldız geri boşalıyordu. Müzik
    /// komutu kabul etmezse hemen, 15 sn'de yerleşmezse Müzik'in dediğine dönülür.
    private func set<Value: Equatable>(
        _ mode: Mode, _ property: ReferenceWritableKeyPath<AppleMusicFeatures, Value?>, to target: Value,
        reading: @escaping (AppleMusicController.PlaybackModes) -> Value?, command: @escaping () async -> Bool
    ) {
        let previous = self[keyPath: property]
        self[keyPath: property] = target
        confirmTasks[mode]?.cancel()
        confirmTasks[mode] = Task {
            var actual = previous
            if await command() {
                for seconds in [1, 2, 2, 2, 3, 5] {
                    try? await Task.sleep(for: .seconds(seconds))
                    guard !Task.isCancelled else { return }
                    guard let modes = await AppleMusicController.fetchPlaybackModes() else { continue }
                    actual = reading(modes)
                    if actual == target { break }
                }
            }
            guard !Task.isCancelled else { return }
            self[keyPath: property] = actual
            confirmTasks[mode] = nil
        }
    }
}
