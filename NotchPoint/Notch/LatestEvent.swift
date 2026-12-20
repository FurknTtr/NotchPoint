//
//  LatestEvent.swift
//  NotchPoint
//

import Foundation

/// İmleç çentiğe gelince hangi sekmeden açılacağı: panel kapalıyken en son olan olay.
///
/// - Bir dosya indiyse Dosyalar (Son indirilenler açık), ekran görüntüsü / kaydı alındıysa Dosyalar
///   (Son kullanılanlar açık), bir şey kopyalandıysa Pano,
///   bir AI bildirimi geldiyse AI, şarkıyı medya tuşlarıyla değiştirdiysen Müzik. Hangisi en son olduysa o kazanır.
/// - Panel açılınca olay görülmüş sayılır ve silinir; sonraki açılış yine son açık sekmeden.
/// - 10 dakikadan eski olay unutulur. Olay yoksa panel son açık sekmeden açılır.
final class LatestEvent {
    enum Kind {
        case download, screenCapture, copy, agent, music

        var tab: NotchTab {
            switch self {
            case .download, .screenCapture: .files
            case .copy: .clipboard
            case .agent: .ai
            case .music: .music
            }
        }
    }

    private var latest: (kind: Kind, date: Date)?
    private let lifetime: TimeInterval = 10 * 60

    func record(_ kind: Kind) {
        latest = (kind, .now)
    }

    /// Panel açılırken: geçerli bir olay varsa onu verir. Her durumda olayı siler.
    func take() -> Kind? {
        defer { latest = nil }
        guard let latest, Date.now.timeIntervalSince(latest.date) < lifetime else { return nil }
        return latest.kind
    }
}
