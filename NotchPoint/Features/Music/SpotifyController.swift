//
//  SpotifyController.swift
//  NotchPoint
//

import AppKit

/// Spotify: durum, kapak ve kontroller (AppleScript, arka plan kuyruğunda). Komutlar sadece
/// Spotify açıkken gönderilir (AppleScript kapalı uygulamayı açardı).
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
    static func fetchState() async -> NowPlaying.Update? {
        guard AppleScriptRunner.isRunning(bundleID) else { return nil }
        let script = """
        tell application "Spotify"
            if player state is stopped then return "stopped"
            set t to current track
            return (player state as string) & "\(separator)" & (name of t) & "\(separator)" & (artist of t) & "\(separator)" & (album of t) & "\(separator)" & (id of t) & "\(separator)" & (duration of t)
        end tell
        """
        guard let result = await AppleScriptRunner.run(script)?.stringValue else { return nil }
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
            position: await fetchPosition()
        )
    }

    /// Şarkının kaçıncı saniyesinde olunduğu (sözleri eşitlemek için).
    static func fetchPosition() async -> Double? {
        guard AppleScriptRunner.isRunning(bundleID) else { return nil }
        return await AppleScriptRunner.run("tell application \"Spotify\" to return player position")?.doubleValue
    }

    /// Spotify kapağı bir web adresi olarak verir; resim oradan indirilir (~640px).
    static func fetchArtwork() async -> Data? {
        guard AppleScriptRunner.isRunning(bundleID),
              let urlString = await AppleScriptRunner.run("tell application \"Spotify\" to return artwork url of current track")?.stringValue,
              let url = URL(string: urlString),
              let (data, _) = try? await URLSession.shared.data(from: url)
        else { return nil }
        return data
    }

    /// Şarkıda verilen saniyeye atlar (söze tıklanınca).
    static func seek(to seconds: Double) async { await send("set player position to \(seconds)") }

    /// Karıştırma açık mı? Spotify'ın "akıllı karıştırma"sı AppleScript'te ayrı görünmez.
    static func fetchShuffling() async -> Bool? {
        guard AppleScriptRunner.isRunning(bundleID) else { return nil }
        return await AppleScriptRunner.run("tell application \"Spotify\" to return shuffling")?.booleanValue
    }

    static func setShuffling(_ isOn: Bool) async { await send("set shuffling to \(isOn)") }

    /// Şarkı, albüm veya liste adresini (`spotify:track:…`, `spotify:album:…`) çalar; `context`
    /// verilirse şarkı o albüm/listenin içinden çalınır (sonra oradan devam eder).
    /// Spotify penceresini öne getirir; normalde Web API ile çalınır, bu sadece yedek yol.
    static func play(uri: String, context: String? = nil) async {
        // Adresler AppleScript metnine gömülüyor; tırnak/ters bölü içeren adres kabul edilmez.
        func isSafe(_ value: String) -> Bool {
            value.hasPrefix("spotify:") && !value.contains("\"") && !value.contains("\\")
        }
        guard isSafe(uri) else { return }
        if let context, isSafe(context) {
            await send("play track \"\(uri)\" in context \"\(context)\"")
        } else {
            await send("play track \"\(uri)\"")
        }
    }

    /// `play(uri:)` Spotify'ı öne getirir. Kullanıcı Spotify'da değilken buna yol açtıysak Spotify
    /// gizlenir (⌘H; izin gerektirmez, çalma sürer) ve odak önceki uygulamaya geri verilir.
    /// Spotify öne gelmeyi biraz geç yapabildiği için en fazla 3 sn beklenir.
    static func hideAfterActivation(returningTo previous: NSRunningApplication?) {
        let hider = ActivationHider(bundleID: bundleID, previous: previous)
        hider.start(timeout: .seconds(3))
    }

    static func playPause() async { await send("playpause") }
    static func next() async { await send("next track") }
    static func previous() async { await send("previous track") }

    private static func send(_ command: String) async {
        guard AppleScriptRunner.isRunning(bundleID) else { return }
        await AppleScriptRunner.run("tell application \"Spotify\" to \(command)")
    }
}

/// Bir uygulama öne geldiği an onu gizleyip önceki uygulamaya döner; tek seferlik.
private final class ActivationHider {
    private let bundleID: String
    private let previous: NSRunningApplication?
    private var observer: NSObjectProtocol?

    init(bundleID: String, previous: NSRunningApplication?) {
        self.bundleID = bundleID
        self.previous = previous
    }

    func start(timeout: Duration) {
        // Komut dönene kadar zaten öne gelmiş olabilir.
        if let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == bundleID {
            hide(front)
            return
        }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let app, app.bundleIdentifier == bundleID else { return }
                hide(app)
            }
        }
        // Gelmezse dinleyici kaldırılır (sonradan kullanıcı Spotify'ı kendisi açarsa gizlenmesin).
        Task {
            try? await Task.sleep(for: timeout)
            stop()
        }
    }

    private func hide(_ app: NSRunningApplication) {
        stop()
        app.hide()
        previous?.activate()
    }

    private func stop() {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
    }
}
