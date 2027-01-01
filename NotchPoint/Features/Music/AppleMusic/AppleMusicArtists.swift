//
//  AppleMusicArtists.swift
//  NotchPoint
//

import Foundation
import MusicKit

/// Apple Music'te çalan şarkının sanatçıları ve profil adresleri. Ortak şarkıda Apple hepsini ayrı ayrı veriyor
/// ("Jordana & TV Girl"); adında & olan tek sanatçı da ("Simon & Garfunkel") bölünmeden geliyor.
///
/// Apple şarkı adındaki konuğu sanatçı saymıyor: "Low (feat. T-Pain)"de yalnızca Flo Rida gelir (ölçüldü, 2027-01-01).
enum AppleMusicArtists {
    /// `songID`: şarkı çentikten açıldıysa katalog numarası; Müzik'in kendi bildirdiği şarkıda yok, aranır.
    /// Hangi şarkı olduğundan emin olunamazsa boş döner: yanlış sanatçıyı açmaktansa bulunamadığı söylenir.
    static func find(songID: String?, title: String, artist: String, album: String, duration: Double) async throws -> [MusicArtist] {
        if let songID {
            return artists(of: try await songs([MusicItemID(songID)]).first)
        }
        var search = MusicCatalogSearchRequest(term: "\(title) \(artist)", types: [Song.self])
        search.limit = 25
        let found = try await AppleMusicSearch.retrying { try await search.response() }.songs
            .filter { NowPlaying.isSame($0.title, title) && NowPlaying.isSame($0.artistName, artist) }
        guard !found.isEmpty else { return [] }

        let songs = try await songs(found.map(\.id))
        let match = songs.first { NowPlaying.isSame($0.albumTitle ?? "", album) }
            ?? songs.first { duration > 0 && abs(($0.duration ?? 0) - duration) <= 3 }
        if let match { return artists(of: match) }
        // Albümü ve süresi tutan yok: adı ve sanatçısı aynı bütün kayıtlar aynı kişilerinse yine eminiz.
        return Set(songs.map { Set(artists(of: $0)) }).count == 1 ? artists(of: songs.first) : []
    }

    private static func songs(_ ids: [MusicItemID]) async throws -> [Song] {
        var request = MusicCatalogResourceRequest<Song>(matching: \.id, memberOf: ids)
        request.properties = [.artists]
        return Array(try await AppleMusicSearch.retrying { try await request.response() }.items)
    }

    private static func artists(of song: Song?) -> [MusicArtist] {
        (song?.artists ?? []).compactMap { artist in artist.url.map { MusicArtist(name: artist.name, url: $0) } }
    }
}
