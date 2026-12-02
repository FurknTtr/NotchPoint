//
//  SpotifyController.swift
//  NotchPoint
//

import AppKit

/// Spotify: durum, kapak ve kontroller (AppleScript). Komutlar sadece Spotify açıkken gönderilir
/// (AppleScript kapalı uygulamayı açardı).
enum SpotifyController {
    static let bundleID = "com.spotify.client"
    static let notificationName = Notification.Name("com.spotify.client.PlaybackStateChanged")

    private static let separator = "|||"

    /// Bildirimden: "Player State", "Name", "Artist", "Album", "Track ID",
    /// "Duration" (milisaniye), "Playback Position" (saniye).
    static func parse(_ info: [AnyHashable: Any]) -> NowPlaying.Update {
        let state = info["Player State"] as? String ?? ""
        return NowPlaying.Update(
            source: .spotify,
            state: NowPlaying.State(rawState: state),
            title: info["Name"] as? String,
            artist: info["Artist"] as? String,
            album: info["Album"] as? String,
            trackID: info["Track ID"] as? String,
            duration: (info["Duration"] as? NSNumber).map { $0.doubleValue / 1000 },
            position: (info["Playback Position"] as? NSNumber)?.doubleValue
        )
    }

    /// Açılışta veya sekme açılınca anlık durum.
    static func fetchState() -> NowPlaying.Update? {
        guard AppleScriptRunner.isRunning(bundleID) else { return nil }
        let script = """
        tell application "Spotify"
            if player state is stopped then return "stopped"
            set t to current track
            return (player state as string) & "\(separator)" & (name of t) & "\(separator)" & (artist of t) & "\(separator)" & (album of t) & "\(separator)" & (id of t) & "\(separator)" & (duration of t)
        end tell
        """
        guard let result = AppleScriptRunner.run(script)?.stringValue else { return nil }
        let parts = result.components(separatedBy: separator)
        guard parts.count == 6 else {
            return NowPlaying.Update(source: .spotify, state: .stopped)
        }
        return NowPlaying.Update(
            source: .spotify,
            state: NowPlaying.State(rawState: parts[0]),
            title: parts[1],
            artist: parts[2],
            album: parts[3],
            trackID: parts[4],
            duration: Double(parts[5]).map { $0 / 1000 },
            position: fetchPosition()
        )
    }

    /// Şarkının kaçıncı saniyesinde olunduğu (sözleri eşitlemek için).
    static func fetchPosition() -> Double? {
        guard AppleScriptRunner.isRunning(bundleID) else { return nil }
        return AppleScriptRunner.run("tell application \"Spotify\" to return player position")?.doubleValue
    }

    /// Spotify kapağı bir web adresi olarak verir; resim oradan indirilir (~640px).
    static func fetchArtwork() async -> Data? {
        guard AppleScriptRunner.isRunning(bundleID),
              let urlString = AppleScriptRunner.run("tell application \"Spotify\" to return artwork url of current track")?.stringValue,
              let url = URL(string: urlString),
              let (data, _) = try? await URLSession.shared.data(from: url)
        else { return nil }
        return data
    }

    /// Şarkıda verilen saniyeye atlar (söze tıklanınca).
    static func seek(to seconds: Double) { send("set player position to \(seconds)") }

    static func playPause() { send("playpause") }
    static func next() { send("next track") }
    static func previous() { send("previous track") }

    private static func send(_ command: String) {
        guard AppleScriptRunner.isRunning(bundleID) else { return }
        AppleScriptRunner.run("tell application \"Spotify\" to \(command)")
    }
}
