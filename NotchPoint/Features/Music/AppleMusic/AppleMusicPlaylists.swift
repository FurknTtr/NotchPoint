//
//  AppleMusicPlaylists.swift
//  NotchPoint
//

import AppKit

// Kişinin Müzik'teki çalma listeleri: arama kutusu boşken görünür (düzeni Spotify'ınkiyle aynı).
// Hepsi Müzik'in kendi komutlarıyla (AppleScript) okunur ve çalınır; Apple Music arama izni gerekmez.

nonisolated struct AppleMusicPlaylist: Identifiable, Sendable {
    /// Müzik'in kalıcı kimliği.
    let id: String
    let name: String
}

nonisolated struct AppleMusicPlaylistTrack: Identifiable, Sendable {
    /// Aynı şarkı listede iki kez olabilir; liste kimliği her satıra özel.
    let id = UUID()
    let persistentID: String
    let title: String
    let artist: String
    let album: String
}

// MARK: - Komutlar

extension AppleMusicController {
    static let playlistPageSize = 50

    // Ad içinde geçmeyecek ayırıcılar: satırın alanları ve listenin öğeleri.
    private static let fieldSeparator = "\u{1E}"
    private static let itemSeparator = "\u{1F}"

    /// `columns`: her biri bir liste döndüren ifadeler. Sütunlar tek seferde okunur; satır satır sormak yavaş.
    /// Hata ya da Müzik kapalıysa `nil`.
    private static func columns(_ columns: [String], setup: String) async -> [[String]]? {
        guard AppleScriptRunner.isRunning(bundleID) else { return nil }
        let reads = columns.enumerated().map { "set c\($0) to \($1)" }.joined(separator: "\n")
        let joined = columns.indices.map { "(c\($0) as text)" }.joined(separator: " & \"\(fieldSeparator)\" & ")
        let script = """
        tell application "Music"
        \(setup)
        \(reads)
        end tell
        set AppleScript's text item delimiters to "\(itemSeparator)"
        return \(joined)
        """
        guard let text = await AppleScriptRunner.run(script)?.stringValue else { return nil }
        let result = text.components(separatedBy: fieldSeparator).map { $0.isEmpty ? [] : $0.components(separatedBy: itemSeparator) }
        // Bir sütun eksik geldiyse satırlar kayar; yanlış ad göstermektense vazgeçilir.
        guard result.count == columns.count, Set(result.map(\.count)).count <= 1 else { return nil }
        return result
    }

    /// Kitaplık, klasör ve Müzik'in kendi özel listeleri hariç.
    static func fetchPlaylists() async -> [AppleMusicPlaylist]? {
        let all = "(every playlist whose special kind is none)"
        guard let columns = await columns(["persistent ID of \(all)", "name of \(all)"], setup: "") else { return nil }
        return zip(columns[0], columns[1]).map { AppleMusicPlaylist(id: $0, name: $1) }
    }

    private static func find(_ playlist: AppleMusicPlaylist) -> String {
        "set p to (first playlist whose persistent ID is \"\(playlist.id)\")"
    }

    /// `offset`'ten başlayan en fazla 50 şarkı, listenin kendi sırasıyla.
    static func fetchTracks(of playlist: AppleMusicPlaylist, offset: Int) async -> [AppleMusicPlaylistTrack]? {
        let setup = """
        \(find(playlist))
        set n to count of tracks of p
        if n ≤ \(offset) then return "\(String(repeating: fieldSeparator, count: 3))"
        set e to \(offset + playlistPageSize)
        if e > n then set e to n
        """
        let range = "of (tracks \(offset + 1) thru e of p)"
        guard let columns = await columns(["persistent ID", "name", "artist", "album"].map { "\($0) \(range)" }, setup: setup)
        else { return nil }
        return columns[0].indices.map {
            AppleMusicPlaylistTrack(persistentID: columns[0][$0], title: columns[1][$0], artist: columns[2][$0], album: columns[3][$0])
        }
    }

    /// Listenin kapağı; kendi kapağı yoksa ilk şarkınınki.
    static func fetchCover(of playlist: AppleMusicPlaylist) async -> Data? {
        guard AppleScriptRunner.isRunning(bundleID) else { return nil }
        let script = """
        tell application "Music"
            \(find(playlist))
            if (count of artworks of p) > 0 then return data of artwork 1 of p
            if (count of tracks of p) > 0 then
                if (count of artworks of track 1 of p) > 0 then return data of artwork 1 of track 1 of p
            end if
            return "none"
        end tell
        """
        guard let output = await AppleScriptRunner.run(script), output.stringValue != "none", !output.data.isEmpty else { return nil }
        return output.data
    }

    /// Listeyi baştan ya da verilen şarkıdan çalar; liste oradan devam eder. Şarkı sırayla değil kimlikle bulunur:
    /// Müzik'te karıştırma açıkken sıra numaraları değişebiliyor ("fixed indexing").
    static func play(_ playlist: AppleMusicPlaylist, from track: AppleMusicPlaylistTrack?) async {
        guard AppleScriptRunner.isRunning(bundleID) else { return }
        let target = track.map { "(first track of p whose persistent ID is \"\($0.persistentID)\")" } ?? "p"
        await AppleScriptRunner.run("""
        tell application "Music"
            \(find(playlist))
            play \(target)
        end tell
        """)
    }
}

// MARK: - Durum

@Observable
final class AppleMusicPlaylistBrowser {
    static let shared = AppleMusicPlaylistBrowser()

    private(set) var playlists: [AppleMusicPlaylist] = []
    private(set) var isLoading = false
    private(set) var failed = false
    /// Görünen satırların kapakları (küçültülmüş, yalnızca bellekte).
    private(set) var covers: [AppleMusicPlaylist.ID: NSImage] = [:]

    /// Şarkıları gösterilen liste (`nil`: liste listesi).
    private(set) var openPlaylist: AppleMusicPlaylist?
    private(set) var tracks: [AppleMusicPlaylistTrack] = []
    private(set) var isLoadingTracks = false
    private(set) var canLoadMoreTracks = false
    private(set) var tracksFailed = false

    @ObservationIgnored private var requestedCovers: Set<AppleMusicPlaylist.ID> = []

    private init() {}

    /// Alan her açıldığında yeniden okunur (yeni liste görünsün); eski liste yüklenirken kalır.
    func reload() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            defer { isLoading = false }
            if let fresh = await AppleMusicController.fetchPlaylists() {
                playlists = fresh
                failed = false
            } else {
                failed = playlists.isEmpty
            }
        }
    }

    /// Satır görününce kapağı bir kez istenir; görünmeyen listeler için Müzik'e sorulmaz.
    func loadCover(of playlist: AppleMusicPlaylist) {
        guard requestedCovers.insert(playlist.id).inserted else { return }
        Task {
            guard let data = await AppleMusicController.fetchCover(of: playlist), let image = await Self.thumbnail(data) else {
                // Müzik o an cevap veremediyse satır yeniden görününce bir daha denenir.
                requestedCovers.remove(playlist.id)
                return
            }
            covers[playlist.id] = NSImage(cgImage: image, size: NSSize(width: 28, height: 28))
        }
    }

    /// Satırda 28 pt (Retina'da 56 px) gösterilir; büyük hali bellekte tutulmaz.
    @concurrent
    private nonisolated static func thumbnail(_ data: Data) async -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 56,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }

    func open(_ playlist: AppleMusicPlaylist) {
        close()
        openPlaylist = playlist
        loadTracks()
    }

    /// Aşağı kaydırınca sonraki 50.
    func loadMoreTracks() {
        guard canLoadMoreTracks, !isLoadingTracks else { return }
        loadTracks()
    }

    private func loadTracks() {
        guard let playlist = openPlaylist else { return }
        isLoadingTracks = true
        Task {
            let page = await AppleMusicController.fetchTracks(of: playlist, offset: tracks.count)
            // Bu arada başka liste açıldıysa onun yüklemesi sürüyor.
            guard openPlaylist?.id == playlist.id else { return }
            tracks += page ?? []
            canLoadMoreTracks = page?.count == AppleMusicController.playlistPageSize
            tracksFailed = page == nil && tracks.isEmpty
            isLoadingTracks = false
        }
    }

    func close() {
        openPlaylist = nil
        tracks = []
        canLoadMoreTracks = false
        tracksFailed = false
        isLoadingTracks = false
    }

    func play(_ playlist: AppleMusicPlaylist, from track: AppleMusicPlaylistTrack? = nil) {
        Task { await AppleMusicController.play(playlist, from: track) }
    }

    func isCurrent(_ track: AppleMusicPlaylistTrack) -> Bool {
        NowPlaying.shared.source == .appleMusic
            && NowPlaying.shared.trackID == AppleMusicController.trackID(name: track.title, artist: track.artist, album: track.album)
    }
}
