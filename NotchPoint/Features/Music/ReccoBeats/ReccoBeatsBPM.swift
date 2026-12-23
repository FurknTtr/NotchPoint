//
//  ReccoBeatsBPM.swift
//  NotchPoint
//

import CryptoKit
import Foundation

/// Şarkının temposu (BPM), ReccoBeats'in anahtarsız API'sinden. Sadece Dinamik ışık hızı kullanır; BPM için ilk
/// sorulan yer burası (`MusicTempo`).
///
/// Kaldırılabilir diye ayrı: bu klasör silinip `MusicTempo`'daki `ReccoBeatsBPM` satırları çıkarılınca BPM yalnızca
/// Deezer'dan gelir. Şartlar (2026-12-23 okundu): kişisel ve ticari kullanım ücretsiz, anma şartı yok; sınır
/// yayınlanmamış, aşılınca 429 döner; haber vermeden değişebilir ya da kapanabilir.
///
/// - Spotify'da çalan şarkı Spotify kimliğiyle sorulur. Kimliği olmayan şarkı (Apple Music, Spotify'daki yerel dosya)
///   Deezer'dan gelen ISRC'yle (kaydın kodu) sorulur.
/// - Adla arama kullanılmaz: ReccoBeats'in araması sadece şarkı adına bakıyor ("sanatçı şarkı" yazınca sonuç yok),
///   Get Lucky, Happy gibi genel adlarda sanatçının şarkısı ilk 50 sonuca girmiyor.
/// - Bir ISRC'ye birden çok kayıt gelir (aynı kayıt birçok albümde, derlemede); tempoları her zaman aynı değil.
///   Sanatçısı tutanlardan en popüler olanın (asıl albüm) temposu alınır. Ortanca denendi (2026-12-23, 83 şarkı),
///   çoğunluk yanlışken yanıldı: Bohemian Rhapsody'de 19 kaydın 17'si iki katı (144, asıl kayıt 71), I Will Always
///   Love You'da 67 ile 134 yarı yarıya (ortanca 74, asıl kayıt 67.5). Aynı ISRC'ye başka şarkı ya da cover da
///   karışabiliyor (Resimdeki Gözyaşları'na "Bu Son Olsun", Dreams'e başka sanatçının cover'ı); sanatçı kontrolü onları
///   ayıklar. Sanatçısı tutan yoksa (adı iki yerde farklı yazılmış olabilir) hepsinin en popüleri.
/// - Ölçülenler (2026-12-23, 50 tanınmış şarkı): ISRC'yle 50'sinde BPM var (Deezer'da 40'tan 26). Deezer'la ikisinde
///   de olanlarda sayılar aynı; 3'ünde Deezer iki katı (Karma Police 151 / 75). Bazı yavaş şarkılarda burada da iki
///   katı (Someone Like You 135, gerçekte ~68); olduğu gibi alınır.
///
/// Enerji de buradan gelir (0–1, sesten; sözlere bakmaz): ışığın genel hızını yükseltir ya da düşürür (`MusicTempo`).
///
/// Giden bilgi: Spotify kimliği ya da ISRC. Sonuç diskte saklanır, aynı şarkı tekrar sorulmaz (bulunamayan 7 gün
/// sonra yeniden denenir).
nonisolated enum ReccoBeatsBPM {
    struct Tempo: Codable {
        let bpm: Double
        /// 0–1; yoksa `nil`.
        let energy: Double?
    }

    private struct Cached: Codable {
        /// `nil`: bulunamadı ya da BPM'i yok.
        let tempo: Tempo?
        let fetchedAt: Date
    }

    private struct Features: Decodable {
        let tempo: Double?
        let energy: Double?
    }

    private struct FeaturesList: Decodable {
        let content: [Features]
    }

    private struct TrackList: Decodable {
        struct Track: Decodable {
            struct Artist: Decodable { let name: String }
            let id: String
            let artists: [Artist]
            let popularity: Int?
        }
        let content: [Track]
    }

    /// Bulunan değerler ya da bulunamadı (saklanır); ağ hatası ayrı (saklanmaz).
    private enum Lookup {
        case found(Features?)
        case failed
    }

    private static let baseURL = "https://api.reccobeats.com/v1"
    private static let retryNotFoundAfter: TimeInterval = 7 * 24 * 3600

    private static let directory: URL = {
        let directory = AppSupport.directory.appending(path: "ReccoBeats", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    /// `spotify:track:<kimlik>` → kimlik; Spotify'daki yerel dosyalarda (`spotify:local:…`) ve Apple Music'te `nil`.
    static func spotifyID(from trackID: String?) -> String? {
        let prefix = "spotify:track:"
        guard let trackID, trackID.hasPrefix(prefix) else { return nil }
        let id = String(trackID.dropFirst(prefix.count))
        return id.isEmpty ? nil : id
    }

    /// `nil`: bulunamadı, BPM'i yok ya da ağ hatası.
    @concurrent
    static func tempo(spotifyID: String) async -> Tempo? {
        await cached("spotify|\(spotifyID)") { await fetch(spotifyID: spotifyID) }
    }

    /// `artist`: çalan şarkının sanatçısı, ISRC'ye karışan başka şarkıları ayıklamak için.
    /// `nil`: bulunamadı, BPM'i yok ya da ağ hatası.
    @concurrent
    static func tempo(isrc: String, artist: String) async -> Tempo? {
        // "popular": ortancayla saklanmış eski sonuçlar kullanılmasın.
        await cached("isrc-popular|\(isrc.uppercased())|\(artist.lowercased())") { await fetch(isrc: isrc, artist: artist) }
    }

    private static func cached(_ key: String, fetch: () async -> Lookup) async -> Tempo? {
        // "2": enerji eklenmeden önce saklananlar kullanılmasın.
        let file = directory.appending(path: hash("2|" + key) + ".json")
        if let data = try? Data(contentsOf: file),
           let cached = try? JSONDecoder().decode(Cached.self, from: data),
           cached.tempo != nil || Date.now.timeIntervalSince(cached.fetchedAt) < retryNotFoundAfter {
            return cached.tempo
        }
        guard case .found(let found) = await fetch() else { return nil }  // Ağ hatası: saklanmaz.
        let tempo = found.flatMap { features in
            features.tempo.flatMap { $0 > 0 ? Tempo(bpm: $0, energy: features.energy) : nil }
        }
        if let data = try? JSONEncoder().encode(Cached(tempo: tempo, fetchedAt: .now)) {
            try? data.write(to: file, options: .atomic)
        }
        return tempo
    }

    /// Spotify kimliğine tek kayıt gelir.
    private static func fetch(spotifyID: String) async -> Lookup {
        var components = URLComponents(string: "\(baseURL)/audio-features")
        components?.queryItems = [URLQueryItem(name: "ids", value: spotifyID)]
        guard let url = components?.url,
              case .ok(let list) = await get(url, as: FeaturesList.self) else { return .failed }
        return .found(list.content.first)
    }

    /// ISRC'nin kayıtlarından sanatçısı tutan en popüler olanın değerleri.
    private static func fetch(isrc: String, artist: String) async -> Lookup {
        var components = URLComponents(string: "\(baseURL)/track")
        components?.queryItems = [URLQueryItem(name: "ids", value: isrc)]
        guard let url = components?.url,
              case .ok(let list) = await get(url, as: TrackList.self) else { return .failed }
        let sameArtist = list.content.filter { track in
            track.artists.contains { $0.name.lowercased() == artist.lowercased() }
        }
        guard let track = (sameArtist.isEmpty ? list.content : sameArtist).max(by: { ($0.popularity ?? 0) < ($1.popularity ?? 0) })
        else { return .found(nil) }
        guard let url = URL(string: "\(baseURL)/track/\(track.id)/audio-features") else { return .failed }
        switch await get(url, as: Features.self) {
        case .ok(let features): return .found(features)
        case .notFound: return .found(nil)
        case .failed: return .failed
        }
    }

    private enum Response<T> {
        case ok(T)
        case notFound
        case failed
    }

    private static func get<T: Decodable>(_ url: URL, as type: T.Type) async -> Response<T> {
        let request = URLRequest(url: url, timeoutInterval: 10)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode
        else { return .failed }
        if status == 404 { return .notFound }
        guard status == 200, let value = try? JSONDecoder().decode(T.self, from: data) else { return .failed }
        return .ok(value)
    }

    private static func hash(_ key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
