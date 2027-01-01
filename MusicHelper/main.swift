//
//  main.swift
//  MusicHelper
//

import MediaPlayer

/// İki işi var: numarası verilen Apple Music şarkısını Müzik uygulamasında başlatmak (`play`) ya da çalanın arkasına
/// eklemek (`queue`). Sonra kapanır. Ayrı bir uygulama olmasının nedeni: Müzik'i yöneten çalar macOS'ta yalnızca Mac
/// Catalyst'e açık. Şarkının çalıp çalmadığını NotchPoint, Müzik'in bildiriminden anlar (`AppleMusicHelper.swift`).
guard CommandLine.arguments.count == 3 else { exit(2) }
let command = CommandLine.arguments[1], songID = CommandLine.arguments[2]

// Müzik cevap vermezse arkada açık kalmasın.
DispatchQueue.global().asyncAfter(deadline: .now() + 20) { exit(3) }

Task {
    // MusicKit'in `SystemMusicPlayer`'ı Mac'te sıra kuramıyor (9205, macOS 27.0.1); mağaza numarasıyla kurulan çalışıyor.
    let player = MPMusicPlayerController.systemMusicPlayer
    switch command {
    case "play":
        player.setQueue(with: [songID])
        do { try await player.prepareToPlay() } catch { exit(1) }
        player.play()
    case "queue":
        // Art arda eklenenler ekleme sırasıyla çalıyor; `append` ise sırayı karıştırıyordu (ölçüldü, macOS 27.0.1).
        player.prepend(MPMusicPlayerStoreQueueDescriptor(storeIDs: [songID]))
    default:
        exit(2)
    }
    // Komut Müzik'e ulaşsın; çalma, yardımcı kapandıktan sonra sürüyor (ölçüldü).
    try? await Task.sleep(for: .milliseconds(300))
    exit(0)
}
RunLoop.main.run()
