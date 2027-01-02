//
//  AppleMusicHelper.swift
//  NotchPoint
//

import Foundation

/// Apple Music şarkısını Müzik uygulamasında çaldıran ya da sıraya ekleyen küçük yardımcıyı (`MusicHelper`) açar.
/// Yardımcı komutu verip kapanır; şarkının gerçekten başladığı Müzik'in kendi bildiriminden anlaşılır.
enum AppleMusicHelper {
    /// `true`: Müzik şarkıyı çalmaya başladı.
    static func play(songID: String, title: String) async -> Bool {
        await hasStarted(title) { await run("play", songID) } ?? false
    }

    /// Komutu verir, Müzik'in şarkıyı bildirmesini bekler. `nil`: Müzik komutu kabul etmedi.
    static func hasStarted(_ title: String, after command: () async -> Bool) async -> Bool? {
        // Bildirim 0,2–1,6 sn'de geliyor (ölçüldü); dinlemeye komuttan önce başlanır.
        let start = PlaybackStart(title: title)
        defer { start.stop() }
        return await command() ? await start.wait(for: .seconds(6)) : nil
    }

    /// Çalan şarkının arkasına ekler. `true`: komut Müzik'e verildi.
    static func addToQueue(songID: String) async -> Bool { await run("queue", songID) }

    /// Listenin şarkılarını verilen sırayla Müzik'in sırasına koyup çalar. `false`: Müzik almadı ya da izin yok.
    static func playList(_ playlistID: String, trackIDs: [String]) async -> Bool {
        await run("list", playlistID, trackIDs.joined(separator: ","))
    }

    /// Yardımcı uygulama olarak değil alt süreç olarak açılır: macOS Apple Music iznini o zaman NotchPoint'ten soruyor
    /// (sistem kaydında görüldü), kişi ikinci bir izin penceresi görmez. Açılamazsa ekrana sistem uyarısı da çıkmaz.
    private static func run(_ arguments: String...) async -> Bool {
        let url = Bundle.main.bundleURL.appending(path: "Contents/Helpers/MusicHelper.app")
        guard let executable = Bundle(url: url)?.executableURL else { return false }
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return await withCheckedContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus == 0) }
            do { try process.run() } catch { continuation.resume(returning: false) }
        }
    }
}

/// Müzik'in "çalıyor" bildirimini bir kez bekler.
private final class PlaybackStart {
    private var hasStarted = false
    /// Aynı adlı başka bir kayıt seçildiyse eski şarkının bildirimi yenisi sanılmasın: önce Müzik'in yüklemeye
    /// başladığı ("durdu" ya da adsız "çalıyor") görülür.
    private var isNewTitle: Bool
    private var observer: NSObjectProtocol?

    init(title: String) {
        isNewTitle = !NowPlaying.isSame(NowPlaying.shared.settled.title, title)
        observer = DistributedNotificationCenter.default().addObserver(
            forName: AppleMusicController.notificationName, object: nil, queue: .main
        ) { [weak self] notification in
            let info = notification.userInfo ?? [:]
            MainActor.assumeIsolated {
                // Araya çalan eski şarkının bildirimi de girebiliyor; ada bakılır.
                let update = AppleMusicController.parse(info)
                guard let self, update.state != .paused else { return }
                guard update.state == .playing, let name = update.title, !name.isEmpty else {
                    self.isNewTitle = true
                    return
                }
                if self.isNewTitle, NowPlaying.isSame(name, title) { self.hasStarted = true }
            }
        }
    }

    func stop() {
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
    }

    func wait(for limit: Duration) async -> Bool {
        let deadline = ContinuousClock.now + limit
        while !hasStarted, !Task.isCancelled, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        return hasStarted
    }
}
