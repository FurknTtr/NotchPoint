//
//  DeezerBPM.swift
//  NotchPoint
//

import CryptoKit
import Foundation

/// Şarkının Deezer'daki temposu (BPM) ve ISRC'si (kaydın kodu), Deezer'ın herkese açık, anahtarsız API'sinden.
/// Sadece Dinamik ışık hızı kullanır. Spotify kimliği olmayan şarkılarda (Apple Music, Spotify'daki yerel dosya)
/// ReccoBeats'e ISRC'yle sorulur, oradan gelmezse buradaki BPM alınır (`MusicTempo`).
///
/// Kaldırılabilir diye ayrı: bu klasör silinip `MusicTempo`'daki `DeezerBPM` satırları çıkarılınca BPM yalnızca
/// Spotify'da çalan şarkılarda gelir (ReccoBeats'e Spotify kimliğiyle). (Deezer'ın ticari kullanım şartları
/// yayından önce okunacak; bağış alan açık kaynak bir uygulamada sorun olup olmadığı netleşmedi.)
///
/// Ölçülenler (2026-12-21, 40 tanınmış şarkı): 28'inde BPM var, 12'sinde 0 (yok). Bazı yavaş şarkılarda iki katı
/// ölçülmüş (Karma Police 151, gerçekte ~75); tek sayıdan ayırmanın güvenilir yolu bulunamadı, olduğu gibi alınır.
/// Gelişmiş arama ("artist:… track:…") çoğu şarkıyı bulamadı; düz "sanatçı şarkı" araması hepsini buldu.
/// 2026-12-23, 50 şarkı: "adı içinde geçen ilk şarkı" 2 şarkıda remiksi seçti (I Follow Rivers yerine The Magician
/// Remix); o yüzden önce çalanla aynı süredeki, sonra adı birebir aynı olan seçilir. ISRC 50 şarkının hepsinde var.
///
/// Giden bilgi: sadece şarkının adı ve sanatçısı. Sonuç diskte saklanır, aynı şarkı tekrar sorulmaz
/// (bulunamayan 7 gün sonra yeniden denenir).
nonisolated enum DeezerBPM {
    struct Track: Codable {
        /// `nil`: Deezer'da tempo yok.
        let bpm: Double?
        let isrc: String?
    }

    private struct Cached: Codable {
        /// `nil`: şarkı bulunamadı.
        let track: Track?
        let fetchedAt: Date
    }

    private struct SearchResponse: Decodable {
        struct Track: Decodable {
            struct Artist: Decodable { let name: String }
            let id: Int
            let title: String
            let duration: Double?
            let artist: Artist
        }
        let data: [Track]
    }

    private struct TrackResponse: Decodable {
        let bpm: Double?
        let isrc: String?
    }

    private enum Lookup {
        case found(Track?)
        case failed
    }

    private static let retryNotFoundAfter: TimeInterval = 7 * 24 * 3600
    /// Çalanla Deezer'daki şarkının süresi bu kadar saniye farklıysa aynı sürüm sayılır.
    private static let durationTolerance = 3.0

    private static let directory: URL = {
        let directory = AppSupport.directory.appending(path: "BPM", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    /// `duration`: çalan şarkının süresi (saniye; bilinmiyorsa `nil` ya da 0), doğru sürümü seçmek için.
    /// `nil`: bulunamadı ya da ağ hatası.
    @concurrent
    static func track(title: String, artist: String, duration: Double?) async -> Track? {
        let seconds = duration.flatMap { $0 > 0 ? $0 : nil }
        let file = directory.appending(path: cacheKey(title: title, artist: artist, duration: seconds) + ".json")
        if let data = try? Data(contentsOf: file),
           let cached = try? JSONDecoder().decode(Cached.self, from: data),
           cached.track?.bpm != nil || Date.now.timeIntervalSince(cached.fetchedAt) < retryNotFoundAfter {
            return cached.track
        }

        guard case .found(let track) = await fetch(title: title, artist: artist, duration: seconds) else { return nil }  // Ağ hatası: saklanmaz.
        if let data = try? JSONEncoder().encode(Cached(track: track, fetchedAt: .now)) {
            try? data.write(to: file, options: .atomic)
        }
        return track
    }

    private static func fetch(title: String, artist: String, duration: Double?) async -> Lookup {
        let name = LyricsService.baseTitle(title)
        var components = URLComponents(string: "https://api.deezer.com/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: "\(artist) \(name)"),
            URLQueryItem(name: "limit", value: "10"),
        ]
        guard let url = components?.url,
              let search: SearchResponse = await get(url) else { return .failed }
        // Sanatçı birebir, şarkı adı içeriyor olmalı (yanlış şarkının temposu alınmasın). Bunlardan önce çalanla
        // aynı süredeki, sonra adı birebir aynı olan, yoksa ilki (remiks ya da canlı kayıt seçilmesin).
        let candidates = search.data.filter {
            $0.artist.name.lowercased() == artist.lowercased() && $0.title.lowercased().contains(name.lowercased())
        }
        let sameDuration = duration.flatMap { duration in
            candidates.first { $0.duration.map { abs($0 - duration) <= durationTolerance } ?? false }
        }
        let sameTitle = candidates.first { $0.title.lowercased() == title.lowercased() }
        guard let found = sameDuration ?? sameTitle ?? candidates.first else { return .found(nil) }
        guard let details: TrackResponse = await get(URL(string: "https://api.deezer.com/track/\(found.id)")!) else { return .failed }
        let bpm = details.bpm.flatMap { $0 > 0 ? $0 : nil }
        let isrc = details.isrc.flatMap { $0.isEmpty ? nil : $0 }
        return .found(Track(bpm: bpm, isrc: isrc))
    }

    private static func get<T: Decodable>(_ url: URL) async -> T? {
        let request = URLRequest(url: url, timeoutInterval: 10)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    /// Süre de anahtarda: aynı ad ve sanatçıyla farklı sürümler (remiks, canlı) ayrı saklanır.
    private static func cacheKey(title: String, artist: String, duration: Double?) -> String {
        let key = "\(artist.lowercased())|\(title.lowercased())|\(duration.map { String(Int($0.rounded())) } ?? "")"
        return SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
