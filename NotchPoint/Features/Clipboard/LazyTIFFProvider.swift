//
//  LazyTIFFProvider.swift
//  NotchPoint
//

import AppKit

/// Panoya "TIFF istenirse üretirim" sözü bırakır. TIFF sıkıştırılmamış ve büyük olduğu
/// (ekran görüntüsünde 10–30 MB) için kart tıklanınca hemen üretilmez; çoğu uygulama
/// PNG aldığından çoğu zaman hiç üretilmez. Eski uygulamalar TIFF isterse o anda üretilir.
final class LazyTIFFProvider: NSObject, NSPasteboardItemDataProvider {
    private let pngURL: URL

    init(pngURL: URL) {
        self.pngURL = pngURL
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        guard type == .tiff,
              let png = try? Data(contentsOf: pngURL),
              let tiff = NSImage(data: png)?.tiffRepresentation
        else { return }
        item.setData(tiff, forType: .tiff)
    }
}
