//
//  ClipboardMonitor.swift
//  NotchPoint
//

import AppKit

/// Panoyu izler. macOS'ta pano değişikliği için bildirim yok; tek yol sistemin
/// `changeCount` sayacına bakmak. Her 0,5 sn'de bir tek bir sayı okunur — maliyeti yok denecek kadar az.
/// Sayaç her kopyalamada artar (bizim 50 sınırımızla ilgisi yok); farklıysa pano okunur.
final class ClipboardMonitor {
    static let shared = ClipboardMonitor()

    private let pasteboard = NSPasteboard.general
    /// Uygulama açılırken panoda olan şey geçmişe eklenmez.
    private var lastChangeCount = NSPasteboard.general.changeCount
    private var task: Task<Void, Never>?
    /// NotchPoint'un kendi yazdığı (ör. AI'daki "Kopyala") pano sayacı: geçmişe girer ama dışarıdan kopyalama sayılmaz.
    private var ownChangeCount: Int?

    /// Başka bir uygulamada bir şey kopyalanınca (çentik Pano'dan açılsın diye).
    var onCopy: (() -> Void)?

    private let interval: Duration = .milliseconds(500)

    private init() {}

    func start() {
        guard task == nil else { return }
        task = Task { [weak self, interval] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                self?.check()
            }
        }
    }

    /// Geçmişten bir öğe panoya geri konduğunda çağrılır; bu değişiklik yeni kopyalama sayılmaz.
    func ignoreCurrentChange() {
        lastChangeCount = pasteboard.changeCount
    }

    /// NotchPoint panoya kendisi yazınca, yazdıktan hemen sonra çağrılır.
    func noteOwnCopy() {
        ownChangeCount = pasteboard.changeCount
    }

    private func check() {
        let changeCount = pasteboard.changeCount
        guard changeCount != lastChangeCount else { return }
        lastChangeCount = changeCount

        guard let snapshot = ClipboardCapture.snapshot(of: pasteboard) else { return }
        ClipboardStore.shared.capture(snapshot)
        if changeCount != ownChangeCount { onCopy?() }
    }
}
