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
    private(set) var repeatMode: SpotifyAPI.RepeatMode?
    /// `nil`: çalan şarkı favorilenemiyor veya bilinmiyor.
    private(set) var isFavorite: Bool?

    /// Düğmeye basıldıktan sonra Müzik'in gerçek durumunu bir kez daha okuyan iş.
    @ObservationIgnored private var confirmTask: Task<Void, Never>?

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
        isFavorite = modes?.isFavorite
    }

    // MARK: - Düğmeler

    /// Düğmeler anında değişir; komut gittikten 1 sn sonra Müzik'in gerçek durumu okunur.
    func toggleShuffle() {
        guard let isShuffling else { return }
        self.isShuffling = !isShuffling
        send { await AppleMusicController.setShuffling(!isShuffling) }
    }

    /// Müzik'teki sıra: kapalı → tümünü tekrarla → bu şarkıyı tekrarla → kapalı.
    func cycleRepeatMode() {
        guard let current = repeatMode else { return }
        let next: SpotifyAPI.RepeatMode = switch current {
        case .off: .context
        case .context: .track
        case .track: .off
        }
        repeatMode = next
        send { await AppleMusicController.setRepeatMode(next) }
    }

    func toggleFavorite() {
        guard let isFavorite else { return }
        self.isFavorite = !isFavorite
        send { await AppleMusicController.setFavorite(!isFavorite) }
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
