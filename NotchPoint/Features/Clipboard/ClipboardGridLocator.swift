//
//  ClipboardGridLocator.swift
//  NotchPoint
//

import AppKit

/// "Fare şu an hangi kartın üstünde?" — kartların aydınlanmasına güvenmez, sorulduğu anda farenin gerçek yerinden hesaplar.
/// Ölçüler pencere koordinatında (sol üst başlangıç); kaydırmada sürekli değiştiği için gözlemlenmez, görünümü yenilemez.
final class ClipboardGridLocator {
    var gridFrame = CGRect.zero
    /// Izgaranın görünen kısmı (kaydırma alanı).
    var viewport = CGRect.zero
    /// Klavyeyle kart seçildiği andaki fare yeri: fare o zamandan beri oynamadıysa seçili kart geçerli.
    private var mouseAtKeyMove: NSPoint?

    func didMoveByKeyboard() {
        mouseAtKeyMove = NSEvent.mouseLocation
    }

    var hasMouseMovedSinceKeyboard: Bool { mouseAtKeyMove != NSEvent.mouseLocation }

    func indexUnderMouse(count: Int) -> Int? {
        guard let window = NSApp.keyWindow as? NotchPanel else { return nil }
        let point = window.mouseLocationOutsideOfEventStream
        return index(at: CGPoint(x: point.x, y: window.frame.height - point.y), count: count)
    }

    func index(at point: CGPoint, count: Int) -> Int? {
        guard viewport.contains(point), gridFrame.contains(point) else { return nil }
        let spacing = ClipboardTab.gridSpacing
        // Izgaranın kendi genişliğinden: kaydırma çubuğu hep görünen Mac'lerde kaydırma alanından dar.
        let columns = ClipboardTab.columnCount(width: gridFrame.width)
        let width = (gridFrame.width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        let x = point.x - gridFrame.minX
        let y = point.y - gridFrame.minY
        let column = Int(x / (width + spacing))
        let row = Int(y / (ClipboardCard.height + spacing))
        // Kartların arasındaki boşluk.
        guard x - CGFloat(column) * (width + spacing) <= width,
              y - CGFloat(row) * (ClipboardCard.height + spacing) <= ClipboardCard.height else { return nil }
        let index = row * columns + column
        return column < columns && index < count ? index : nil
    }
}
