//
//  AppleMusicController.swift
//  NotchPoint
//

import AppKit

/// Apple Music (Müzik uygulaması): durum, kapak ve kontroller (AppleScript).
/// Komutlar sadece Müzik açıkken gönderilir (AppleScript kapalı uygulamayı açardı).
enum AppleMusicController {
    static let bundleID = "com.apple.Music"
    static let notificationName = Notification.Name("com.apple.Music.playerInfo")

    private static let separator = "|||"

    /// Bildirimden: "Player State", "Name", "Artist", "Album", "PersistentID", "Total Time" (milisaniye).
    /// Konum bildirimde yok; ayrıca sorulur.
    static func parse(_ info: [AnyHashable: Any]) -> NowPlaying.Update {
        let state = info["Player State"] as? String ?? ""
        let persistentID = (info["PersistentID"] as? NSNumber).map { String($0.int64Value) }
        return NowPlaying.Update(
            source: .appleMusic,
            state: NowPlaying.State(rawState: state),
            title: info["Name"] as? String,
            artist: info["Artist"] as? String,
            album: info["Album"] as? String,
            trackID: persistentID,
            duration: (info["Total Time"] as? NSNumber).map { $0.doubleValue / 1000 },
            position: fetchPosition()
        )
    }

    static func fetchState() -> NowPlaying.Update? {
        guard AppleScriptRunner.isRunning(bundleID) else { return nil }
        // Süre ondalıklı; metne çevrilirken bölgeye göre virgül çıkmasın diye milisaniye tamsayı.
        let script = """
        tell application "Music"
            if player state is stopped then return "stopped"
            set t to current track
            return (player state as string) & "\(separator)" & (name of t) & "\(separator)" & (artist of t) & "\(separator)" & (album of t) & "\(separator)" & (persistent ID of t) & "\(separator)" & ((duration of t) * 1000 div 1)
        end tell
        """
        guard let result = AppleScriptRunner.run(script)?.stringValue else { return nil }
        let parts = result.components(separatedBy: separator)
        guard parts.count == 6 else {
            return NowPlaying.Update(source: .appleMusic, state: .stopped)
        }
        return NowPlaying.Update(
            source: .appleMusic,
            state: NowPlaying.State(rawState: parts[0]),
            title: parts[1],
            artist: parts[2],
            album: parts[3],
            trackID: parts[4],
            duration: Double(parts[5]).map { $0 / 1000 },
            position: fetchPosition()
        )
    }

    static func fetchPosition() -> Double? {
        guard AppleScriptRunner.isRunning(bundleID) else { return nil }
        return AppleScriptRunner.run("tell application \"Music\" to return player position")?.doubleValue
    }

    /// Müzik kapağı doğrudan görsel verisi olarak verir (internet gerekmez). Orijinal boyutta
    /// gelir (3000px olabilir); gösterilmeden önce küçültülür.
    static func fetchArtwork() -> Data? {
        guard AppleScriptRunner.isRunning(bundleID) else { return nil }
        let script = """
        tell application "Music"
            if (count of artworks of current track) is 0 then return missing value
            return data of artwork 1 of current track
        end tell
        """
        guard let data = AppleScriptRunner.run(script)?.data, !data.isEmpty else { return nil }
        return data
    }

    /// Şarkıda verilen saniyeye atlar (söze tıklanınca).
    static func seek(to seconds: Double) { send("set player position to \(seconds)") }

    static func playPause() { send("playpause") }
    static func next() { send("next track") }
    static func previous() { send("previous track") }

    private static func send(_ command: String) {
        guard AppleScriptRunner.isRunning(bundleID) else { return }
        AppleScriptRunner.run("tell application \"Music\" to \(command)")
    }
}
