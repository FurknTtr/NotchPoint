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
    private var expiryTask: Task<Void, Never>?

    /// Bekleyen olayın sekmesi değişince: olay gelince, panel açılıp görülünce ya da 10 dakika dolup unutulunca.
    var onPendingTabChange: ((NotchTab?) -> Void)?
    /// Pano en son görüldüğünden beri yapılan kopyalamalar (son 10 dakika).
    private var copies: [Date] = []

    func record(_ kind: Kind) {
        latest = (kind, .now)
        onPendingTabChange?(kind.tab)
        expiryTask?.cancel()
        expiryTask = Task { [weak self, lifetime] in
            try? await Task.sleep(for: .seconds(lifetime))
            guard !Task.isCancelled, let self else { return }
            latest = nil
            onPendingTabChange?(nil)
        }
    }

    /// Kopyalama, ayardaki sayıya 10 dakika içinde ulaşınca olay olur; ulaşmazsa hiç olmamış sayılır
    /// (önceki olay geçerli kalır). Sayaç çentiği açıp kapatınca değil, Pano görülünce sıfırlanır.
    func recordCopy(needed: Int) {
        guard needed > 0 else { return }
        copies = copies.filter { Date.now.timeIntervalSince($0) < lifetime } + [.now]
        if copies.count >= needed { record(.copy) }
    }

    func clipboardSeen() {
        copies = []
    }

    /// Panel açılırken: geçerli bir olay varsa onu verir. Her durumda olayı siler.
    func take() -> Kind? {
        defer {
            latest = nil
            expiryTask?.cancel()
            onPendingTabChange?(nil)
        }
        guard let latest, Date.now.timeIntervalSince(latest.date) < lifetime else { return nil }
        return latest.kind
    }
}
