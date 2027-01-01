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
/// Apple Music'te MusicKit'ten bulunur, izin ilk basışta istenir.
///
/// Spotify uygulaması (bildirimi de AppleScript de) ortak şarkılarda sadece ilk sanatçıyı veriyor (ölçüldü, 2026-12-22:
/// "Starlight"); hepsi Web API'de. Müzik sekmesi açıkken şarkı başına bir kez alınır ve satırda hepsi yazar; sekme kapalıyken
/// istek gitmez. Sadece bellekte durur (son şarkınınki), diske yazılmaz. Apple Music adları zaten birleşik veriyor.
@Observable
final class ArtistProfile {
    static let shared = ArtistProfile()

    /// Birden çok sanatçı bulununca seçim listesi; boşsa liste kapalı.
    var choices: [MusicArtist] = []
    private(set) var isLoading = false
    /// Sanatçı bulunamadıysa ya da istek hata verdiyse kısa açıklama; birkaç saniye sonra kaybolur.
    private(set) var notice: String?

    /// Spotify'da son alınan şarkının sanatçıları.
    private var spotifyArtists: (trackID: String, artists: [MusicArtist])?

    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var fetchingTrackID: String?
    @ObservationIgnored private var isTabVisible = false

    private init() {}

    /// Satırda yazan ad: Spotify'da sanatçılar alındıysa hepsi, yoksa uygulamanın verdiği.
    var displayName: String {
        let nowPlaying = NowPlaying.shared
        if nowPlaying.source == .spotify, let artists = cachedArtists(for: nowPlaying.trackID), artists.count > 1 {
            return artists.map(\.name).joined(separator: ", ")
        }
        return nowPlaying.artist
    }

    func showArtist() {
        let nowPlaying = NowPlaying.shared
        guard nowPlaying.hasTrack, !isLoading, let source = nowPlaying.source else { return }
        let (title, artist, trackID) = (nowPlaying.title, nowPlaying.artist, nowPlaying.trackID)
        let (album, duration) = (nowPlaying.album, nowPlaying.duration)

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
                case .spotify: artists = try await fetchSpotifyArtists(trackID ?? "")
                case .appleMusic:
                    guard await AppleMusicSearch.requestPermissionIfNeeded() else {
                        showNotice(loc("Sanatçının profilini açmak için Apple Music izni gerekiyor."))
                        return
                    }
                    artists = try await AppleMusicArtists.find(
                        songID: AppleMusicSearch.shared.currentSongID, title: title, artist: artist, album: album, duration: duration)
                }
            } catch {
                showNotice(source == .appleMusic ? AppleMusicSearch.message(for: error) : error.localizedDescription)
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

    // MARK: - Spotify sanatçıları

    func tabDidAppear() {
        isTabVisible = true
        prefetch()
    }

    func tabDidDisappear() {
        isTabVisible = false
        choices = []
    }

    /// Şarkı değişince açık seçim listesi kapanır; sekme açıksa yeni şarkının sanatçıları alınır.
    func trackDidChange() {
        choices = []
        if isTabVisible { prefetch() }
    }

    private func prefetch() {
        let nowPlaying = NowPlaying.shared
        guard nowPlaying.source == .spotify, nowPlaying.hasTrack, SpotifyFeatures.shared.isConnected,
              let trackID = nowPlaying.trackID, cachedArtists(for: trackID) == nil, fetchingTrackID != trackID
        else { return }
        // Hata olursa sessiz kalır: satırda uygulamanın verdiği ad durur, basınca yeniden denenir.
        Task { _ = try? await fetchSpotifyArtists(trackID) }
    }

    private func fetchSpotifyArtists(_ trackID: String) async throws -> [MusicArtist] {
        if let artists = cachedArtists(for: trackID) { return artists }
        fetchingTrackID = trackID
        defer { if fetchingTrackID == trackID { fetchingTrackID = nil } }
        let artists = try await SpotifyAPI.artists(ofTrack: trackID)
        spotifyArtists = (trackID, artists)
        return artists
    }

    private func cachedArtists(for trackID: String?) -> [MusicArtist]? {
        guard let trackID, spotifyArtists?.trackID == trackID else { return nil }
        return spotifyArtists?.artists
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
