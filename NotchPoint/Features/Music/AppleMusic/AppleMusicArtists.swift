//
//  AppleMusicArtists.swift
//  NotchPoint
//

import Foundation

/// Apple Music'te çalan şarkının sanatçıları. Müzik uygulaması AppleScript'e sanatçının (ve şarkının) mağaza kimliğini
/// vermiyor, sadece adı; profil Apple'ın iTunes aramasından bulunur (ücretsiz, anahtarsız).
///
/// Ölçülenler (2026-12-22): şarkı aramasında ortak şarkılar ("Jordana & TV Girl") birleşik adla gelir ama profil
/// adresi sadece ilk sanatçınınki. "Simon & Garfunkel" gibi adında & olan tek sanatçılar da var; bu yüzden ad önce
/// bölünmez, ilk sanatçının gerçek adına bakılır. Öbür sanatçılar sanatçı aramasında adlarıyla bulunur.
enum AppleMusicArtists {
    @concurrent
    nonisolated static func find(title: String, artist: String) async -> [MusicArtist] {
        guard !title.isEmpty, !artist.isEmpty, let primary = await primaryArtist(title: title, artist: artist) else { return [] }
        var artists = [primary]
        // Adı şarkının sanatçısıyla aynıysa tek sanatçıdır (adında & olsa bile).
        guard !same(primary.name, artist) else { return artists }
        for name in names(in: artist) + featuredNames(in: title) where !artists.contains(where: { same($0.name, name) }) {
            if let other = await findArtist(named: name) { artists.append(other) }
        }
        return artists
    }

    // MARK: - Arama

    /// Şarkı aramasında sanatçı adı tutan sonucun profili; gerçek adı ayrıca sorulur (ortak şarkıda ilk sanatçınınki).
    private nonisolated static func primaryArtist(title: String, artist: String) async -> MusicArtist? {
        let songs = await search(["term": "\(artist) \(title)", "entity": "song", "limit": "10"])
        guard let id = songs.first(where: { same($0.artistName, artist) })?.artistId else { return nil }
        let lookup = await results("https://itunes.apple.com/lookup", ["id": String(id)])
        return lookup.first.flatMap(musicArtist)
    }

    /// Sanatçı aramasında adı tutan ilk sonuç; büyük-küçük harfi de tutan önce ("HAYLA" ve "Hayla" ayrı sanatçılar).
    private nonisolated static func findArtist(named name: String) async -> MusicArtist? {
        let found = await search(["term": name, "entity": "musicArtist", "limit": "5"])
        let match = found.first { $0.artistName == name } ?? found.first { same($0.artistName, name) }
        return match.flatMap(musicArtist)
    }

    private nonisolated static func search(_ query: [String: String]) async -> [Result] {
        await results("https://itunes.apple.com/search", query.merging(["media": "music"]) { $1 })
    }

    private nonisolated static func results(_ address: String, _ query: [String: String]) async -> [Result] {
        var components = URLComponents(string: address)
        // Kullanıcının mağazası (Türkiye'deki sanatçılar ABD mağazasında olmayabilir).
        let country = Locale.current.region?.identifier ?? "US"
        components?.queryItems = query.merging(["country": country]) { $1 }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components?.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(Response.self, from: data)
        else { return [] }
        return response.results
    }

    private nonisolated static func musicArtist(_ result: Result) -> MusicArtist? {
        guard let name = result.artistName,
              var components = (result.artistLinkUrl ?? result.artistViewUrl).flatMap(URLComponents.init(string:))
        else { return nil }
        components.query = nil  // "?uo=4" iTunes'un takip eki
        return components.url.map { MusicArtist(name: name, url: $0) }
    }

    // MARK: - Adlar

    /// "Kygo, HAYLA & Joel Corry" → üç ad.
    private nonisolated static func names(in artist: String) -> [String] {
        var names = [artist]
        for separator in [", ", " & ", " x ", " X ", " feat. ", " ft. "] {
            names = names.flatMap { $0.components(separatedBy: separator) }
        }
        return names.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Apple Music konuk sanatçıyı şarkı adına yazıyor: "Low (feat. T-Pain)".
    private nonisolated static func featuredNames(in title: String) -> [String] {
        guard let match = title.firstMatch(of: /[(\[](?:feat\.|ft\.|with) ([^)\]]+)[)\]]/) else { return [] }
        return names(in: String(match.1))
    }

    private nonisolated static func same(_ lhs: String?, _ rhs: String) -> Bool {
        lhs?.compare(rhs, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    // MARK: - Yanıt

    nonisolated private struct Response: Decodable {
        let results: [Result]
    }

    nonisolated private struct Result: Decodable {
        let artistId: Int?
        let artistName: String?
        let artistViewUrl: String?
        let artistLinkUrl: String?
    }
}
