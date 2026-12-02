//
//  Lyrics.swift
//  NotchPoint
//

import CryptoKit
import Foundation

/// Şarkı sözleri. Zamanlıysa (`synced`) satırlar şarkıyla birlikte akar; değilse düz metin.
nonisolated struct Lyrics: Codable, Sendable {
    /// `Equatable`: söz listesi her saniye değil, sadece satır değişince yeniden çizilsin.
    struct Line: Codable, Sendable, Equatable {
        /// Satırın başladığı saniye.
        let time: Double
        let text: String
    }

    var synced: [Line]
    var plain: [String]

    var isSynced: Bool { !synced.isEmpty }

    /// Verilen saniyede söylenen satır (ilk satırdan önceyse `nil`).
    func lineIndex(at position: Double) -> Int? {
        synced.lastIndex { $0.time <= position }
    }

    /// LRC biçimi: "[dd:ss.xx] metin". Bir satırda birden çok zaman olabilir.
    static func parseLRC(_ lrc: String) -> [Line] {
        let stamp = /\[(\d+):(\d+(?:[.:]\d+)?)\]/
        var lines: [Line] = []
        for row in lrc.split(whereSeparator: \.isNewline) {
            let matches = row.matches(of: stamp)
            guard let last = matches.last else { continue }
            let text = row[last.range.upperBound...].trimmingCharacters(in: .whitespaces)
            for match in matches {
                guard let minutes = Double(match.output.1),
                      let seconds = Double(match.output.2.replacingOccurrences(of: ":", with: "."))
                else { continue }
                // Boş satırlar müzik arası; nota işaretiyle gösterilir.
                lines.append(Line(time: minutes * 60 + seconds, text: text.isEmpty ? "♪" : text))
            }
        }
        return lines.sorted { $0.time < $1.time }
    }
}

/// Sözleri LRCLIB'den (lrclib.net; ücretsiz, açık, anahtar gerektirmez) alır.
/// Her şarkı bir kez indirilir (~1–2 KB) ve `Application Support/NotchPoint/Lyrics/` içinde saklanır;
/// tekrar çalınca internete çıkılmaz. Bulunamayanlar da kaydedilir, 7 gün sonra yeniden denenir.
nonisolated enum LyricsService {
    enum Result: Sendable {
        case found(Lyrics)
        case notFound
        /// İnternet yok veya sunucu cevap vermedi (kaydedilmez, sonra yeniden denenir).
        case failed
    }

    private struct Cached: Codable {
        let lyrics: Lyrics?
        let fetchedAt: Date
    }

    private struct Record: Decodable {
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    private static let retryNotFoundAfter: TimeInterval = 7 * 24 * 3600

    private static let directory: URL = {
        let directory = AppSupport.directory.appending(path: "Lyrics", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    @concurrent
    static func lyrics(title: String, artist: String, duration: Double) async -> Result {
        let cacheURL = directory.appending(path: cacheKey(title: title, artist: artist, duration: duration) + ".json")

        if let data = try? Data(contentsOf: cacheURL),
           let cached = try? JSONDecoder().decode(Cached.self, from: data) {
            if let lyrics = cached.lyrics { return .found(lyrics) }
            if Date.now.timeIntervalSince(cached.fetchedAt) < retryNotFoundAfter { return .notFound }
        }

        guard let records = await search(title: title, artist: artist) else { return .failed }
        var lyrics = bestMatch(in: records, duration: duration)
        // Spotify adları "… - Remastered 2011", "(feat. X)" gibi ekler taşıyabiliyor; söz
        // kaynağında şarkı çoğu zaman düz adıyla kayıtlı. Bulunamazsa eksiz adla bir kez daha aranır.
        let plainTitle = baseTitle(title)
        if lyrics == nil, plainTitle != title, !plainTitle.isEmpty {
            guard let retry = await search(title: plainTitle, artist: artist) else { return .failed }
            lyrics = bestMatch(in: retry, duration: duration)
        }
        if let data = try? JSONEncoder().encode(Cached(lyrics: lyrics, fetchedAt: .now)) {
            try? data.write(to: cacheURL, options: .atomic)
        }
        return lyrics.map(Result.found) ?? .notFound
    }

    private static func search(title: String, artist: String) async -> [Record]? {
        var components = URLComponents(string: "https://lrclib.net/api/search")
        components?.queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
        ]
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        // LRCLIB istemcilerin kendini tanıtmasını istiyor.
        request.setValue("NotchPoint (kişisel macOS uygulaması)", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return (try? JSONDecoder().decode([Record].self, from: data)) ?? []
    }

    /// Süresi tutan (±5 sn) kayıtlar arasından zamanlı olanı tercih eder; farklı bir sürümün
    /// (canlı, remix) sözleri kaymasın diye süresi tutmayanlar alınmaz.
    private static func bestMatch(in records: [Record], duration: Double) -> Lyrics? {
        let candidates = records.filter { record in
            guard record.instrumental != true else { return false }
            guard duration > 0, let recordDuration = record.duration else { return true }
            return abs(recordDuration - duration) <= 5
        }

        if let synced = candidates.lazy.compactMap(\.syncedLyrics).first(where: { !$0.isEmpty }) {
            let lines = Lyrics.parseLRC(synced)
            if !lines.isEmpty {
                return Lyrics(synced: lines, plain: lines.map(\.text))
            }
        }
        if let plain = candidates.lazy.compactMap(\.plainLyrics).first(where: { !$0.isEmpty }) {
            return Lyrics(synced: [], plain: plain.components(separatedBy: .newlines))
        }
        return nil
    }

    /// "Smells Like Teen Spirit - Remastered" → "Smells Like Teen Spirit";
    /// "Song (feat. X) [Live]" → "Song". Sadece ilk arama boş dönünce kullanılır.
    static func baseTitle(_ title: String) -> String {
        var result = title
        // " - " sonrası (Remastered, Live, Radio Edit, 2011 Remaster…)
        if let range = result.range(of: " - ") {
            result = String(result[..<range.lowerBound])
        }
        // Parantez ve köşeli parantez içindekiler: (feat. X), (with Y), [Live], (Remastered)
        result = result.replacing(/\s*[\(\[][^\)\]]*[\)\]]/, with: "")
        return result.trimmingCharacters(in: .whitespaces)
    }

    private static func cacheKey(title: String, artist: String, duration: Double) -> String {
        let key = "\(artist.lowercased())|\(title.lowercased())|\(Int(duration.rounded()))"
        return SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Çalan şarkının sözleri. Şarkı değişince yeniden yüklenir; sekme kapanıp açılınca kaybolmaz.
@Observable
final class LyricsStore {
    static let shared = LyricsStore()

    enum State {
        case idle
        case loading
        case loaded(Lyrics)
        case notFound
        case failed
    }

    private(set) var state: State = .idle
    @ObservationIgnored private var loadedTrackID: String?
    @ObservationIgnored private var task: Task<Void, Never>?

    private init() {}

    /// Sözler zaten bu şarkı içinse bir şey yapmaz. Başarısız denemeler yeniden denenir.
    func load(for nowPlaying: NowPlaying) {
        guard nowPlaying.hasTrack, let trackID = nowPlaying.trackID else { return }
        if trackID == loadedTrackID, !isFailed { return }

        loadedTrackID = trackID
        task?.cancel()
        state = .loading
        let title = nowPlaying.title
        let artist = nowPlaying.artist
        let duration = nowPlaying.duration

        task = Task {
            let result = await LyricsService.lyrics(title: title, artist: artist, duration: duration)
            guard !Task.isCancelled, loadedTrackID == trackID else { return }
            switch result {
            case .found(let lyrics): state = .loaded(lyrics)
            case .notFound: state = .notFound
            case .failed: state = .failed
            }
        }
    }

    private var isFailed: Bool {
        if case .failed = state { return true }
        return false
    }
}
