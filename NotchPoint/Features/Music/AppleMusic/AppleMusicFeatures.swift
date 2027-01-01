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

    /// Düğmeye basıldıktan sonra Müzik'in gerçek durumunu bir kez daha okuyan iş.
    @ObservationIgnored private var confirmTask: Task<Void, Never>?
    /// Basılan yıldızın Müzik'te yerleşmesini bekleyen iş; sürerken okunan eski değer yıldızı değiştirmez.
    @ObservationIgnored private var favoriteTask: Task<Void, Never>?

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

    /// NowPlaying çağırır: Müzik'te şarkı değişti (favori şarkıya göre değişir).
    func trackDidChange() {
        favoriteTask?.cancel()
        favoriteTask = nil
        isFavorite = nil
        refresh()
    }

    /// Müzik paneli açıldı.
    func panelDidAppear() {
        guard NowPlaying.shared.source == .appleMusic else { return }
        refresh()
    }

    func refresh() {
        // Az önce düğmeyle değiştirildiyse onaylama işi zaten okuyacak.
        guard confirmTask == nil else { return }
        Task { apply(await AppleMusicController.fetchPlaybackModes()) }
    }

    private func apply(_ modes: AppleMusicController.PlaybackModes?) {
        isShuffling = modes?.isShuffling
        repeatMode = modes?.repeatMode
        if favoriteTask == nil { isFavorite = modes?.isFavorite }
    }

    // MARK: - Düğmeler

    /// Düğmeler anında değişir; komut gittikten 1 sn sonra Müzik'in gerçek durumu okunur (yıldızda daha uzun).
    func toggleShuffle() {
        guard let isShuffling else { return }
        self.isShuffling = !isShuffling
        send { await AppleMusicController.setShuffling(!isShuffling) }
    }

    /// Müzik'teki sıra: kapalı → tümünü tekrarla → bu şarkıyı tekrarla → kapalı.
    func cycleRepeatMode() {
        guard let current = repeatMode else { return }
        let next: MusicRepeatMode = switch current {
        case .off: .context
        case .context: .track
        case .track: .off
        }
        repeatMode = next
        send { await AppleMusicController.setRepeatMode(next) }
    }

    func toggleFavorite() {
        guard let isFavorite else { return }
        let target = !isFavorite
        self.isFavorite = target
        favoriteTask?.cancel()
        favoriteTask = Task {
            var actual: Bool? = isFavorite
            if await AppleMusicController.setFavorite(target) {
                // Akan şarkıda Müzik favoriyi önce buluta yazıyor; bitene kadar (5–6 sn, ölçüldü) eski değeri söylüyor.
                // Hemen inanılınca dolan yıldız geri boşalıyordu. 15 sn'de yerleşmezse Müzik'in dediği gösterilir.
                for seconds in [1, 2, 2, 2, 3, 5] {
                    try? await Task.sleep(for: .seconds(seconds))
                    guard !Task.isCancelled else { return }
                    actual = await AppleMusicController.fetchPlaybackModes()?.isFavorite
                    if actual == target { break }
                }
            }
            guard !Task.isCancelled else { return }
            self.isFavorite = actual
            favoriteTask = nil
        }
    }

    private func send(_ command: @escaping () async -> Void) {
        confirmTask?.cancel()
        confirmTask = Task {
            await command()
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            apply(await AppleMusicController.fetchPlaybackModes())
            confirmTask = nil
        }
    }
}
