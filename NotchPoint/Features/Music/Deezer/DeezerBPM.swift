//
//  DeezerBPM.swift
//  NotchPoint
//

import CryptoKit
import Foundation

/// Şarkının temposu (BPM), Deezer'ın herkese açık, anahtarsız API'sinden. Sadece Dinamik ışık hızı kullanır.
///
/// Kaldırılabilir diye ayrı: bu klasör silinip `MusicTempo`'daki `DeezerBPM` satırları çıkarılınca Dinamik
/// yalnızca sözlerle çalışır. (Deezer'ın ticari kullanım şartları yayından önce okunacak; bağış alan açık kaynak
/// bir uygulamada sorun olup olmadığı netleşmedi.)
///
/// Ölçülenler (2026-12-21, 40 tanınmış şarkı): 28'inde BPM var, 12'sinde 0 (yok). Bazı yavaş şarkılarda iki katı
/// ölçülmüş (Karma Police 151, gerçekte ~75); tek sayıdan ayırmanın güvenilir yolu bulunamadı, olduğu gibi alınır.
/// Gelişmiş arama ("artist:… track:…") çoğu şarkıyı bulamadı; düz "sanatçı şarkı" araması hepsini buldu.
///
/// Giden bilgi: sadece şarkının adı ve sanatçısı. Sonuç diskte saklanır, aynı şarkı tekrar sorulmaz
/// (bulunamayan 7 gün sonra yeniden denenir).
nonisolated enum DeezerBPM {
    private struct Cached: Codable {
        let bpm: Double?
        let fetchedAt: Date
    }

    private struct SearchResponse: Decodable {
        struct Track: Decodable {
            struct Artist: Decodable { let name: String }
            let id: Int
            let title: String
            let artist: Artist
        }
        let data: [Track]
    }

    private struct TrackResponse: Decodable {
        let bpm: Double?
    }

    private static let retryNotFoundAfter: TimeInterval = 7 * 24 * 3600

    private static let directory: URL = {
        let directory = AppSupport.directory.appending(path: "BPM", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    @concurrent
    static func bpm(title: String, artist: String) async -> Double? {
        let file = directory.appending(path: cacheKey(title: title, artist: artist) + ".json")
        if let data = try? Data(contentsOf: file),
           let cached = try? JSONDecoder().decode(Cached.self, from: data),
           cached.bpm != nil || Date.now.timeIntervalSince(cached.fetchedAt) < retryNotFoundAfter {
            return cached.bpm
        }

        guard let found = await fetch(title: title, artist: artist) else { return nil }  // Ağ hatası: saklanmaz.
        let bpm = found > 0 ? found : nil
        if let data = try? JSONEncoder().encode(Cached(bpm: bpm, fetchedAt: .now)) {
            try? data.write(to: file, options: .atomic)
        }
        return bpm
    }

    /// Bulunduysa BPM (0: Deezer'da tempo yok ya da şarkı bulunamadı); ağ hatasında `nil`.
    private static func fetch(title: String, artist: String) async -> Double? {
        let name = LyricsService.baseTitle(title)
        var components = URLComponents(string: "https://api.deezer.com/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: "\(artist) \(name)"),
            URLQueryItem(name: "limit", value: "10"),
        ]
        guard let url = components?.url,
              let search: SearchResponse = await get(url) else { return nil }
        // Sanatçı birebir, şarkı adı içeriyor olmalı (yanlış şarkının temposu alınmasın).
        guard let track = search.data.first(where: {
            $0.artist.name.lowercased() == artist.lowercased() && $0.title.lowercased().contains(name.lowercased())
        }) else { return 0 }
        guard let details: TrackResponse = await get(URL(string: "https://api.deezer.com/track/\(track.id)")!) else { return nil }
        return details.bpm ?? 0
    }

    private static func get<T: Decodable>(_ url: URL) async -> T? {
        let request = URLRequest(url: url, timeoutInterval: 10)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func cacheKey(title: String, artist: String) -> String {
        let key = "\(artist.lowercased())|\(title.lowercased())"
        return SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
