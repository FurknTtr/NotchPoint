//
//  SpotifyPlaylists.swift
//  NotchPoint
//

import Foundation

// Kitaplıktaki çalma listeleri: arama alanı boşken (büyüteçle açılan sağ alan) görünür. En üstte
// Beğenilen Şarkılar. Listeye tıklayınca şarkıları **son eklenen önce** açılır, aşağı kaydırdıkça
// 50'şer yüklenir; şarkıya tıklayınca o şarkıdan başlar ve liste oradan devam eder. Spotify sadece
// kullanıcının kendi / ortak listelerinin içini veriyor (Şubat 2026); diğerleri ▶ ile çalınabilir.
//
// Deneme özelliği (2026-12-03): kaldırılması gerekirse bu dosya ile SpotifyPlaylistsView.swift
// silinir ve SpotifySearchPane'deki `SpotifyPlaylistsView()` satırı eski "Şarkı veya sanatçı yaz."
// yazısına döndürülür.

nonisolated struct SpotifyPlaylist: Identifiable, Sendable {
    let id: String
    /// Beğenilen Şarkılar için `nil` (Web API'de çalınabilir liste adresi yok).
    let uri: String?
    let name: String
    let subtitle: String
    let imageURL: URL?

    static let likedID = "liked-songs"
    var isLiked: Bool { id == Self.likedID }
}

// MARK: - API

extension SpotifyAPI {
    /// Bir sayfa liste şarkısı ve listenin toplam şarkı sayısı.
    nonisolated struct TrackPage: Sendable {
        /// Şarkı ve listeye eklenme tarihi.
        let tracks: [(track: SpotifyTrack, addedAt: Date?)]
        let total: Int
    }

    static let playlistPageSize = 50

    /// Kullanıcının kitaplığındaki çalma listeleri (kendi + takip ettikleri).
    static func playlists(offset: Int) async throws -> (playlists: [SpotifyPlaylist], hasMore: Bool) {
        let data = try await request("GET", "/me/playlists", query: ["limit": "30", "offset": String(offset)])
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let items = object?["items"] as? [[String: Any]] ?? []
        let playlists = items.compactMap { item -> SpotifyPlaylist? in
            guard let id = item["id"] as? String,
                  let uri = item["uri"] as? String,
                  let name = item["name"] as? String
            else { return nil }
            let owner = (item["owner"] as? [String: Any])?["display_name"] as? String ?? ""
            return SpotifyPlaylist(id: id, uri: uri, name: name, subtitle: owner, imageURL: smallestImage(item["images"]))
        }
        return (playlists, object?["next"] is String)
    }

    /// Listenin `offset`'ten başlayan bir sayfası (listenin kendi sırasıyla). Beğenilen Şarkılar
    /// için `/me/tracks` (Spotify onu zaten son eklenen önce veriyor).
    static func playlistTracks(_ playlist: SpotifyPlaylist, offset: Int) async throws -> TrackPage {
        let query = ["limit": String(playlistPageSize), "offset": String(offset)]
        let data = playlist.isLiked
            ? try await request("GET", "/me/tracks", query: query)
            : try await request("GET", "/playlists/\(playlist.id)/items", query: query)
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let entries = object?["items"] as? [[String: Any]] ?? []
        let dateParser = ISO8601DateFormatter()
        let tracks = entries.compactMap { entry -> (track: SpotifyTrack, addedAt: Date?)? in
            // Şubat 2026'dan beri liste satırında şarkı "item" alanında; "track" artık bir Bool.
            // Beğenilenler (/me/tracks) hâlâ "track" kullanıyor.
            guard let item = (entry["item"] as? [String: Any]) ?? (entry["track"] as? [String: Any]),
                  let uri = item["uri"] as? String,
                  let name = item["name"] as? String
            else { return nil }
            let artist = (item["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ")
                ?? ((item["show"] as? [String: Any])?["name"] as? String) ?? ""
            let image = smallestImage((item["album"] as? [String: Any])?["images"] ?? item["images"])
            let addedAt = (entry["added_at"] as? String).flatMap(dateParser.date(from:))
            return (SpotifyTrack(uri: uri, title: name, artist: artist, imageURL: image), addedAt)
        }
        return TrackPage(tracks: tracks, total: object?["total"] as? Int ?? tracks.count)
    }

    /// Spotify resimleri büyükten küçüğe sıralar; satırda 28 pt için en küçüğü yeter.
    private static func smallestImage(_ value: Any?) -> URL? {
        ((value as? [[String: Any]])?.last?["url"] as? String).flatMap(URL.init(string:))
    }
}

// MARK: - Durum

@Observable
final class SpotifyPlaylistBrowser {
    static let shared = SpotifyPlaylistBrowser()

    private(set) var playlists: [SpotifyPlaylist] = []
    private(set) var isLoading = false
    private(set) var canLoadMore = false
    private(set) var failed = false

    /// Şarkıları gösterilen liste (`nil`: liste listesi).
    private(set) var openPlaylist: SpotifyPlaylist?
    /// Son eklenen önce.
    private(set) var tracks: [SpotifyTrack] = []
    private(set) var isLoadingTracks = false
    /// Spotify listenin içini vermedi (başkasının listesi).
    private(set) var tracksUnavailable = false
    var canLoadMoreTracks: Bool { nextOffset != nil }

    /// Sıradaki sayfanın başlangıcı. Listelerde sondan başa doğru iner (yeni eklenen genelde
    /// sondadır), Beğenilenlerde baştan sona ilerler. `nil`: hepsi yüklendi.
    @ObservationIgnored private var nextOffset: Int?

    private var liked: SpotifyPlaylist {
        SpotifyPlaylist(id: SpotifyPlaylist.likedID, uri: nil, name: loc("Beğenilen Şarkılar"), subtitle: loc("Kitaplığın"), imageURL: nil)
    }

    private init() {}

    /// Alan her açıldığında ilk sayfa yeniden alınır (yeni liste görünsün); eski liste yüklenirken kalır.
    func reload() {
        guard !isLoading, SpotifyAuth.shared.canReadPlaylists else { return }
        isLoading = true
        Task {
            defer { isLoading = false }
            do {
                let page = try await SpotifyAPI.playlists(offset: 0)
                playlists = [liked] + page.playlists
                canLoadMore = page.hasMore
                failed = false
            } catch {
                failed = playlists.isEmpty
            }
        }
    }

    func loadMore() {
        guard !isLoading, canLoadMore else { return }
        isLoading = true
        Task {
            defer { isLoading = false }
            // İlk satır Beğenilenler; Spotify'daki sayım ondan sonra başlıyor.
            guard let page = try? await SpotifyAPI.playlists(offset: playlists.count - 1) else { return }
            playlists += page.playlists
            canLoadMore = page.hasMore
        }
    }

    // MARK: Şarkılar

    func open(_ playlist: SpotifyPlaylist) {
        openPlaylist = playlist
        tracks = []
        tracksUnavailable = false
        isLoadingTracks = true
        nextOffset = nil
        Task {
            do {
                if playlist.isLiked {
                    let page = try await SpotifyAPI.playlistTracks(playlist, offset: 0)
                    guard openPlaylist?.id == playlist.id else { return }
                    tracks = page.tracks.map(\.track)
                    nextOffset = page.tracks.count < page.total ? page.tracks.count : nil
                } else {
                    // Toplamı öğrenmek için ilk sayfa; liste kısaysa zaten hepsi bu.
                    let first = try await SpotifyAPI.playlistTracks(playlist, offset: 0)
                    guard openPlaylist?.id == playlist.id else { return }
                    let lastOffset = max(first.total - SpotifyAPI.playlistPageSize, 0)
                    let page = lastOffset == 0 ? first : try await SpotifyAPI.playlistTracks(playlist, offset: lastOffset)
                    guard openPlaylist?.id == playlist.id else { return }
                    tracks = Self.newestFirst(page.tracks)
                    nextOffset = lastOffset > 0 ? lastOffset : nil
                }
            } catch {
                guard openPlaylist?.id == playlist.id else { return }
                tracksUnavailable = true
            }
            isLoadingTracks = false
        }
    }

    /// Aşağı kaydırınca (son satır görününce) sonraki 50.
    func loadMoreTracks() {
        guard let playlist = openPlaylist, let offset = nextOffset, !isLoadingTracks else { return }
        isLoadingTracks = true
        Task {
            defer { isLoadingTracks = false }
            if playlist.isLiked {
                guard let page = try? await SpotifyAPI.playlistTracks(playlist, offset: offset),
                      openPlaylist?.id == playlist.id
                else { return }
                tracks += page.tracks.map(\.track)
                let loaded = offset + page.tracks.count
                nextOffset = loaded < page.total && !page.tracks.isEmpty ? loaded : nil
            } else {
                // Bir önceki (daha eski) bölüm: offset'in hemen öncesindeki en fazla 50 şarkı.
                let start = max(offset - SpotifyAPI.playlistPageSize, 0)
                guard let page = try? await SpotifyAPI.playlistTracks(playlist, offset: start),
                      openPlaylist?.id == playlist.id
                else { return }
                let slice = Array(page.tracks.prefix(offset - start))
                tracks += Self.newestFirst(slice)
                nextOffset = start > 0 ? start : nil
            }
        }
    }

    func close() {
        openPlaylist = nil
        tracks = []
        nextOffset = nil
    }

    /// Eklenme tarihine göre yeniden eskiye; tarihi olmayan (çok eski kayıtlar) sona.
    private static func newestFirst(_ items: [(track: SpotifyTrack, addedAt: Date?)]) -> [SpotifyTrack] {
        items.enumerated()
            .sorted { lhs, rhs in
                switch (lhs.element.addedAt, rhs.element.addedAt) {
                case let (left?, right?) where left != right: left > right
                // Tarih aynıysa listedeki sırayla tersten (sonradan eklenen önce).
                default: lhs.offset > rhs.offset
                }
            }
            .map(\.element.track)
    }

    // MARK: Çalma

    /// Listeyi baştan ya da verilen şarkıdan çalar.
    func play(_ playlist: SpotifyPlaylist, from trackURI: String? = nil) {
        let spotify = SpotifyFeatures.shared
        if let uri = playlist.uri {
            spotify.play(context: uri, from: trackURI)
        } else if openPlaylist?.id == playlist.id, !tracks.isEmpty {
            // Beğenilenler: yüklenmiş şarkılar ekrandaki sırayla (son eklenen önce).
            spotify.play(tracks: tracks.map(\.uri), from: trackURI)
        } else {
            Task {
                let page = try? await SpotifyAPI.playlistTracks(playlist, offset: 0)
                spotify.play(tracks: (page?.tracks ?? []).map(\.track.uri), from: trackURI)
            }
        }
    }
}
