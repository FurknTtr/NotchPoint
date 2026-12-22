//
//  SpotifyAPI.swift
//  NotchPoint
//

import Foundation

/// Arama sonucunda bir şarkı.
nonisolated struct SpotifyTrack: Identifiable, Sendable {
    /// "Daha fazla" ile aynı şarkı iki kez gelebilir; liste kimliği her satıra özel.
    let id = UUID()
    let uri: String
    let title: String
    let artist: String
    let imageURL: URL?
}

/// Spotify Web API çağrıları (Şubat 2026 sonrası geliştirici modunda kalan uç noktalar).
/// Oynatma komutları (çal, karıştır) AppleScript ile gider; burası sadece AppleScript'in
/// yapamadıkları: beğenme, tekrarla, sıraya ekleme, arama, çalanın albümü.
enum SpotifyAPI {
    enum APIError: LocalizedError {
        case notConnected
        case http(Int, String)

        var errorDescription: String? {
            switch self {
            case .notConnected:
                loc("Spotify'a bağlı değil (Ayarlar › Müzik).")
            // 403'ün sebebi mesajda: hesap geliştirici uygulamasının listesinde değil / Premium yok / o an kısıtlı
            // (ör. çalınan yer tekrarlamaya izin vermiyor). Hepsine "listede misin" demek yanıltıyordu (2026-12-21).
            case .http(403, let message):
                if message.localizedCaseInsensitiveContains("registered") || message.localizedCaseInsensitiveContains("dashboard") {
                    loc("Spotify izin vermedi. Uygulamanın \"User Management\" listesinde hesabın ekli mi?")
                } else if message.localizedCaseInsensitiveContains("premium") {
                    loc("Bunun için Spotify Premium gerekiyor.")
                } else if message.localizedCaseInsensitiveContains("restriction") {
                    loc("Spotify şu an buna izin vermiyor (çalınan yer ya da cihaz desteklemiyor olabilir).")
                } else {
                    loc("Spotify izin vermedi: \(message)")
                }
            case .http(404, _):
                loc("Spotify'da etkin bir oynatıcı bulunamadı.")
            case .http(429, _):
                loc("Spotify çok fazla istek dedi, biraz sonra tekrar dene.")
            case .http(let code, let message):
                loc("Spotify hatası (\(code)): \(message)")
            }
        }
    }

    // MARK: - Beğenme

    static func isSaved(_ uri: String) async throws -> Bool {
        let data = try await request("GET", "/me/library/contains", query: ["uris": uri])
        return (try? JSONSerialization.jsonObject(with: data) as? [Bool])?.first ?? false
    }

    static func setSaved(_ uri: String, saved: Bool) async throws {
        _ = try await request(saved ? "PUT" : "DELETE", "/me/library", query: ["uris": uri])
    }

    // MARK: - Çalma

    /// Şarkı (`uris`) veya albüm/liste (`contextURI`) çalar; `offsetURI` verilirse albüm/liste o
    /// şarkıdan başlar ve oradan devam eder. AppleScript'in `play track` komutu Spotify penceresini
    /// öne getiriyordu; bu komut Spotify'ı arka planda bırakır.
    static func play(uris: [String]? = nil, contextURI: String? = nil, offsetURI: String? = nil) async throws {
        var body: [String: Any] = [:]
        if let uris { body["uris"] = uris }
        if let contextURI { body["context_uri"] = contextURI }
        if let offsetURI { body["offset"] = ["uri": offsetURI] }
        _ = try await request("PUT", "/me/player/play", body: body)
    }

    // MARK: - Sıraya ekleme (arama sonucundan)

    static func addToQueue(_ uri: String) async throws {
        _ = try await request("POST", "/me/player/queue", query: ["uri": uri])
    }

    // MARK: - Arama

    /// Geliştirici modunda bir sayfada en fazla 10 sonuç.
    static func search(_ text: String, offset: Int = 0) async throws -> [SpotifyTrack] {
        let data = try await request("GET", "/search", query: [
            "q": text, "type": "track", "limit": "10", "offset": String(offset),
        ])
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let items = (object?["tracks"] as? [String: Any])?["items"] as? [[String: Any]] ?? []
        return items.compactMap(track(from:))
    }

    // MARK: - Tekrarla

    /// Tekrar modu AppleScript'te sadece aç/kapa olarak görünür; üç hal için Web API.
    static func repeatMode() async throws -> MusicRepeatMode? {
        let data = try await request("GET", "/me/player")
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (object?["repeat_state"] as? String).flatMap(MusicRepeatMode.init(rawValue:))
    }

    static func setRepeatMode(_ mode: MusicRepeatMode) async throws {
        _ = try await request("PUT", "/me/player/repeat", query: ["state": mode.rawValue])
    }

    // MARK: - Çalan

    /// Çalan şarkının albümü (`spotify:album:…`); AppleScript bunu vermiyor.
    static func currentAlbumURI() async throws -> String? {
        let data = try await request("GET", "/me/player/currently-playing")
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let item = object?["item"] as? [String: Any]
        return (item?["album"] as? [String: Any])?["uri"] as? String
    }

    /// Şarkının sanatçıları ve profilleri (`spotify:artist:…`); AppleScript sadece adlarını veriyor.
    /// Spotify'daki yerel dosyalarda (`spotify:local:…`) sanatçının kimliği yok, boş döner.
    static func artists(ofTrack uri: String) async throws -> [MusicArtist] {
        let prefix = "spotify:track:"
        guard uri.hasPrefix(prefix) else { return [] }
        let data = try await request("GET", "/tracks/\(uri.dropFirst(prefix.count))")
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let artists = object?["artists"] as? [[String: Any]] ?? []
        return artists.compactMap { artist in
            guard let name = artist["name"] as? String,
                  let url = (artist["uri"] as? String).flatMap(URL.init(string:))
            else { return nil }
            return MusicArtist(name: name, url: url)
        }
    }

    // MARK: - Altyapı

    private static func track(from item: [String: Any]) -> SpotifyTrack? {
        guard let uri = item["uri"] as? String, let name = item["name"] as? String else { return nil }
        let artists = (item["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }
        // Podcast bölümlerinde sanatçı yerine program adı, albüm kapağı yerine bölüm resmi var.
        let artist = artists?.joined(separator: ", ")
            ?? ((item["show"] as? [String: Any])?["name"] as? String) ?? ""
        let images = ((item["album"] as? [String: Any])?["images"] as? [[String: Any]])
            ?? (item["images"] as? [[String: Any]]) ?? []
        // En küçük resim yeter (satırda 36 pt); Spotify büyükten küçüğe sıralar.
        let imageURL = (images.last?["url"] as? String).flatMap(URL.init(string:))
        return SpotifyTrack(uri: uri, title: name, artist: artist, imageURL: imageURL)
    }

    /// Anahtar süresi dolmuşsa (401) bir kez yenileyip tekrar dener. Boş cevapta (204) boş veri döner.
    /// (Albümler gibi ayrı dosyalardaki eklentiler de kullanır.)
    static func request(
        _ method: String,
        _ path: String,
        query: [String: String] = [:],
        body: [String: Any]? = nil
    ) async throws -> Data {
        let auth = SpotifyAuth.shared
        guard auth.isConnected else { throw APIError.notConnected }

        var components = URLComponents(string: "https://api.spotify.com/v1" + path)!
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        if let body {
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        for attempt in 0..<2 {
            let token = attempt == 0 ? try await auth.accessToken() : try await auth.refresh().accessToken
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401, attempt == 0 { continue }
            guard (200..<300).contains(status) else {
                throw APIError.http(status, Self.message(from: data))
            }
            return data
        }
        throw APIError.http(401, loc("Yetki yenilenemedi"))
    }

    private static func message(from data: Data) -> String {
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return ((object?["error"] as? [String: Any])?["message"] as? String)
            ?? String(data: data, encoding: .utf8) ?? ""
    }
}
