//
//  main.swift
//  MusicHelper
//

import MediaPlayer

/// Üç işi var: numarası verilen Apple Music şarkısını Müzik uygulamasında başlatmak (`play`) ya da çalanın arkasına
/// eklemek (`queue`), bir de kişinin listesindeki şarkıları verilen sırayla çalmak (`list`). Sonra kapanır. Ayrı bir uygulama olmasının nedeni: Müzik'i yöneten çalar macOS'ta yalnızca Mac
/// Catalyst'e açık. Şarkının çalıp çalmadığını NotchPoint, Müzik'in bildiriminden anlar (`AppleMusicHelper.swift`).
guard CommandLine.arguments.count >= 3 else { exit(2) }
let command = CommandLine.arguments[1], songID = CommandLine.arguments[2]

/// `list <liste> <şarkı,şarkı,…>`: Müzik'in onaltılık kimlikleri, çalınacak sırayla. İlk şarkı bulunamazsa `nil`.
func playlistItems() -> MPMediaItemCollection? {
    // İzin burada sorulmaz; izinsiz okumak pencere açardı.
    guard CommandLine.arguments.count == 4, MPMediaLibrary.authorizationStatus() == .authorized,
          let listID = UInt64(songID, radix: 16) else { return nil }
    let query = MPMediaQuery.playlists()
    query.addFilterPredicate(MPMediaPropertyPredicate(value: NSNumber(value: listID), forProperty: MPMediaPlaylistPropertyPersistentID))
    let items = Dictionary((query.collections?.first?.items ?? []).map { ($0.persistentID, $0) }, uniquingKeysWith: { first, _ in first })
    let order = CommandLine.arguments[3].split(separator: ",").map { UInt64($0, radix: 16).flatMap { items[$0] } }
    guard let first = order.first, first != nil else { return nil }
    return MPMediaItemCollection(items: order.compactMap { $0 })
}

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
    case "list":
        guard let items = playlistItems() else { exit(1) }
        // Başlangıç şarkısı ayrıca verilince Müzik onu yok sayıyor, çalarken geçilince de sırayı siliyor (ölçüldü,
        // macOS 27.0.1); bu yüzden sıra basılan şarkıyla başlar.
        player.setQueue(with: items)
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
