//
//  AppleMusicController.swift
//  NotchPoint
//

import AppKit

/// Apple Music (Müzik uygulaması): durum, kapak ve kontroller (AppleScript, arka plan kuyruğunda).
/// Komutlar sadece Müzik açıkken gönderilir (AppleScript kapalı uygulamayı açardı).
enum AppleMusicController {
    static let bundleID = "com.apple.Music"
    static let notificationName = Notification.Name("com.apple.Music.playerInfo")

    private static let separator = "|||"

    /// Şarkı kimliği ad + sanatçı + albümden kurulur. Müzik, Apple Music'ten akan şarkılarda
    /// bildirime "PersistentID" koymuyor (denendi, 2026-12-12: sadece Album, Artist, Composer,
    /// Genre, Name, Player State, Total Time); kimlik hep boş kalınca şarkı değişse de "aynı
    /// şarkı" sanılıyor, kapak / sözler / düğmeler yenilenmiyordu. AppleScript'in kimliği de
    /// bildirimdekinden farklı biçimde (onaltılık); iki yol aynı kimliği üretsin diye ikisi de
    /// bunu kullanır.
    static func trackID(name: String?, artist: String?, album: String?) -> String? {
        guard let name, !name.isEmpty else { return nil }
        return [name, artist ?? "", album ?? ""].joined(separator: "\u{1F}")
    }

    /// Bildirimden: "Player State", "Name", "Artist", "Album", "Total Time" (milisaniye).
    /// Konum bildirimde yok; çağıran ayrıca `fetchPosition()` ile sorar.
    static func parse(_ info: [AnyHashable: Any]) -> NowPlaying.Update {
        let state = info["Player State"] as? String ?? ""
        let name = info["Name"] as? String
        let artist = info["Artist"] as? String
        let album = info["Album"] as? String
        return NowPlaying.Update(
            source: .appleMusic,
            state: NowPlaying.State(rawState: state),
            title: name,
            artist: artist,
            album: album,
            trackID: trackID(name: name, artist: artist, album: album),
            duration: (info["Total Time"] as? NSNumber).map { $0.doubleValue / 1000 }
        )
    }

    static func fetchState() async -> NowPlaying.Update? {
        guard AppleScriptRunner.isRunning(bundleID) else { return nil }
        // Süre ondalıklı; metne çevrilirken bölgeye göre virgül çıkmasın diye milisaniye tamsayı.
        let script = """
        tell application "Music"
            if player state is stopped then return "stopped"
            set t to current track
            return (player state as string) & "\(separator)" & (name of t) & "\(separator)" & (artist of t) & "\(separator)" & (album of t) & "\(separator)" & ((duration of t) * 1000 div 1)
        end tell
        """
        guard let result = await AppleScriptRunner.run(script)?.stringValue else { return nil }
        let parts = result.components(separatedBy: separator)
        guard parts.count == 5 else {
            return NowPlaying.Update(source: .appleMusic, state: .stopped)
        }
        return NowPlaying.Update(
            source: .appleMusic,
            state: NowPlaying.State(rawState: parts[0]),
            title: parts[1],
            artist: parts[2],
            album: parts[3],
            trackID: trackID(name: parts[1], artist: parts[2], album: parts[3]),
            duration: Double(parts[4]).map { $0 / 1000 },
            position: await fetchPosition()
        )
    }

    static func fetchPosition() async -> Double? {
        guard AppleScriptRunner.isRunning(bundleID) else { return nil }
        return await AppleScriptRunner.run("tell application \"Music\" to return player position")?.doubleValue
    }

    /// Müzik kapağı doğrudan görsel verisi olarak verir (internet gerekmez). Orijinal boyutta
    /// gelir (3000px olabilir); gösterilmeden önce küçültülür.
    static func fetchArtwork() async -> Data? {
        guard AppleScriptRunner.isRunning(bundleID) else { return nil }
        // Kapak yoksa (akan bazı şarkılarda Müzik hiç vermiyor; bkz. `searchArtwork`) "none" döner.
        // Eskiden `missing value` dönüyordu: onun 4 baytlık verisi kapak sanılıp boş resim
        // gösteriliyor, yeniden deneme de hiç yapılmıyordu (ölçüldü, 2026-12-12: "bytes=4").
        let script = """
        tell application "Music"
            if (count of artworks of current track) is 0 then return "none"
            return data of artwork 1 of current track
        end tell
        """
        guard let output = await AppleScriptRunner.run(script), output.stringValue != "none", !output.data.isEmpty
        else { return nil }
        return output.data
    }

    // MARK: - Kapak yedeği (iTunes araması)

    /// Müzik, Apple Music'ten akan bazı şarkılarda kapağı AppleScript'e hiç vermiyor (ölçüldü,
    /// 2026-12-12: "We Are the People" 28. saniyede bile 0 kapak; beklemek işe yaramıyor).
    /// O zaman kapak Apple'ın herkese açık iTunes aramasından bulunur (ücretsiz, anahtarsız).
    /// Önce albüm adı da tutan sonuç seçilir; yoksa aynı sanatçının aynı adlı şarkısı (derleme
    /// albümden çalıyorsa orijinal albümün kapağı gelebilir). Sanatçı tutmazsa kapak gösterilmez.
    @concurrent
    nonisolated static func searchArtwork(title: String, artist: String, album: String) async -> Data? {
        guard !title.isEmpty, !artist.isEmpty else { return nil }
        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [
            URLQueryItem(name: "term", value: "\(artist) \(title)"),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "10"),
            // Kullanıcının mağazası (Türkiye'deki şarkılar ABD mağazasında olmayabilir).
            URLQueryItem(name: "country", value: Locale.current.region?.identifier ?? "US"),
        ]
        guard let url = components?.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(ITunesSearchResponse.self, from: data)
        else { return nil }

        func same(_ lhs: String?, _ rhs: String) -> Bool {
            lhs?.compare(rhs, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        let byArtist = response.results.filter { same($0.artistName, artist) }
        let match = byArtist.first { same($0.collectionName, album) }
            ?? byArtist.first { same($0.trackName, title) }
            ?? byArtist.first
        // Arama 100 px'lik adres veriyor; aynı adreste boyut değiştirilerek büyüğü alınır. Kapak
        // zaten 300 px'e küçültülüp gösteriliyor: 300 px indirmek yeterli ve daha hızlı
        // (ölçüldü: 600 px 135 KB / ~0,5–0,7 sn, 300 px 41 KB / ~0,4 sn).
        guard let small = match?.artworkUrl100,
              let large = URL(string: small.replacingOccurrences(of: "100x100bb", with: "300x300bb")),
              let (image, _) = try? await URLSession.shared.data(from: large),
              !image.isEmpty
        else { return nil }
        return image
    }

    nonisolated private struct ITunesSearchResponse: Decodable {
        let results: [ITunesTrack]
    }

    nonisolated private struct ITunesTrack: Decodable {
        let trackName: String?
        let artistName: String?
        let collectionName: String?
        let artworkUrl100: String?
    }

    /// Şarkıda verilen saniyeye atlar (söze tıklanınca).
    static func seek(to seconds: Double) async { await send("set player position to \(seconds)") }

    static func playPause() async { await send("playpause") }
    static func next() async { await send("next track") }
    static func previous() async { await send("previous track") }

    // MARK: - Karıştırma / tekrar / favori

    nonisolated struct PlaybackModes: Sendable {
        let isShuffling: Bool
        let repeatMode: MusicRepeatMode
        /// `nil`: çalan şarkı favorilenemiyor (ör. radyo yayını).
        let isFavorite: Bool?
        let place: Place?
    }

    /// Çalan şarkının Müzik'teki yeri: hangi listenin hangi şarkısı; liste belli değilse arşivin kendisi. Müzik durunca bunu artık söylemiyor (ölçüldü).
    nonisolated struct Place: Sendable {
        let playlistID: String
        let trackID: String
        let isLibrary: Bool
    }

    /// Hepsi tek betikte okunur. Müzik'in tekrar modları: kapalı / tümü / tek şarkı
    /// (Spotify'daki `context` = Müzik'teki "all").
    static func fetchPlaybackModes() async -> PlaybackModes? {
        guard AppleScriptRunner.isRunning(bundleID) else { return nil }
        let script = """
        tell application "Music"
            set f to "unknown"
            try
                set f to (favorited of current track) as string
            end try
            set l to ""
            set i to ""
            set k to false
            try
                set l to persistent ID of current playlist
                set i to persistent ID of current track
                set k to special kind of current playlist is not none
            end try
            return ((shuffle enabled) as string) & "\(separator)" & ((song repeat) as string) & "\(separator)" & f & "\(separator)" & l & "\(separator)" & i & "\(separator)" & (k as string)
        end tell
        """
        guard let parts = await AppleScriptRunner.run(script)?.stringValue?.components(separatedBy: separator),
              parts.count == 6
        else { return nil }
        let repeatMode: MusicRepeatMode = switch parts[1] {
        case "one": .track
        case "all": .context
        default: .off
        }
        // Müzik büyük/küçük harfi tutarsız döndürüyor (denendi: "False|||off|||false").
        return PlaybackModes(
            isShuffling: parts[0].lowercased() == "true",
            repeatMode: repeatMode,
            isFavorite: parts[2] == "unknown" ? nil : parts[2].lowercased() == "true",
            place: parts[3].isEmpty || parts[4].isEmpty ? nil : Place(
                playlistID: parts[3], trackID: parts[4], isLibrary: parts[5].lowercased() == "true")
        )
    }

    // Yazan komutlar `false` dönerse Müzik kabul etmedi.
    static func setShuffling(_ isOn: Bool) async -> Bool { await send("set shuffle enabled to \(isOn)") }

    static func setRepeatMode(_ mode: MusicRepeatMode) async -> Bool {
        let value = switch mode {
        case .off: "off"
        case .context: "all"
        case .track: "one"
        }
        return await send("set song repeat to \(value)")
    }

    static func setFavorite(_ isFavorite: Bool) async -> Bool { await send("set favorited of current track to \(isFavorite)") }

    @discardableResult
    private static func send(_ command: String) async -> Bool {
        guard AppleScriptRunner.isRunning(bundleID) else { return false }
        return await AppleScriptRunner.run("tell application \"Music\" to \(command)") != nil
    }
}
