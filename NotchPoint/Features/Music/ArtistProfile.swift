//
//  ArtistProfile.swift
//  NotchPoint
//

import AppKit

/// Çalan şarkının sanatçılarından biri: adı ve profilinin adresi.
nonisolated struct MusicArtist: Sendable, Hashable, Identifiable {
    let name: String
    /// Spotify'da `spotify:artist:…`, Apple Music'te `https://music.apple.com/…/artist/…`.
    let url: URL
    var id: URL { url }
}

/// Sanatçı adına basılınca: şarkının sanatçıları bulunur; tek sanatçıysa profili hemen açılır, birden çoksa seçtirilir.
/// Uygulama (Spotify ya da Müzik) öne gelir. Spotify'da Web API bağlantısı gerekir (sanatçının kimliği oradan gelir);
/// Apple Music'te sanatçı iTunes aramasından bulunur.
@Observable
final class ArtistProfile {
    static let shared = ArtistProfile()

    /// Birden çok sanatçı bulununca seçim listesi; boşsa liste kapalı.
    var choices: [MusicArtist] = []
    private(set) var isLoading = false
    /// Sanatçı bulunamadıysa ya da istek hata verdiyse kısa açıklama; birkaç saniye sonra kaybolur.
    private(set) var notice: String?

    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    private init() {}

    func showArtist() {
        let nowPlaying = NowPlaying.shared
        guard nowPlaying.hasTrack, !isLoading, let source = nowPlaying.source else { return }
        let (title, artist, trackID) = (nowPlaying.title, nowPlaying.artist, nowPlaying.trackID)

        if source == .spotify, !SpotifyFeatures.shared.isConnected {
            SpotifyFeatures.shared.explainArtistLocked()
            return
        }

        isLoading = true
        Task {
            defer { isLoading = false }
            let artists: [MusicArtist]
            do {
                switch source {
                case .spotify: artists = try await SpotifyAPI.artists(ofTrack: trackID ?? "")
                case .appleMusic: artists = await AppleMusicArtists.find(title: title, artist: artist)
                }
            } catch {
                showNotice(error.localizedDescription)
                return
            }
            // Bu arada şarkı değiştiyse eski şarkının sanatçısı açılmaz.
            guard NowPlaying.shared.trackID == trackID else { return }
            switch artists.count {
            case 0: showNotice(loc("NotchPoint bu sanatçının profilini bulamadı."))
            case 1: open(artists[0])
            default: choices = artists
            }
        }
    }

    func open(_ artist: MusicArtist) {
        choices = []
        if artist.url.scheme == "spotify" {
            NSWorkspace.shared.open(artist.url)
        } else if let music = NSWorkspace.shared.urlForApplication(withBundleIdentifier: AppleMusicController.bundleID) {
            // Adres tarayıcıda değil Müzik'te açılsın.
            NSWorkspace.shared.open([artist.url], withApplicationAt: music, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Şarkı değişince açık seçim listesi kapanır.
    func trackDidChange() {
        choices = []
    }

    private func showNotice(_ message: String) {
        notice = message
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            notice = nil
        }
    }
}
