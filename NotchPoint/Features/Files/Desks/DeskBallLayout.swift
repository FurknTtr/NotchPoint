//
//  DeskBallLayout.swift
//  NotchPoint
//

import CoreGraphics
import Foundation

/// Desk toplarının üst satırdaki yerleri. Toplar sağa yaslı durur ve her birinin sabit bir yuvası vardır. İmleç bir
/// yuvaya gelince o top yuvasında durur, adı solunda açılır, sadece solundakiler kayar.
///
/// Yerler imlecin gezdiği yola bağlı değil: ilk hâlinde yeni yerler bir öncekinin üstüne hesaplanıyordu, toplar arasında
/// gidip geldikçe sıra her seferinde biraz daha sola kaçıyordu.
nonisolated struct DeskBallLayout: Equatable {
    /// Bir topun kapladığı en (tıklama payıyla).
    static let pitch: CGFloat = 32

    let count: Int
    let hasPlus: Bool
    /// Adı açık topun sırası ve adın ekleneceği en.
    var open: (index: Int, nameWidth: CGFloat)?

    static func == (a: Self, b: Self) -> Bool {
        a.count == b.count && a.hasPlus == b.hasPlus && a.open?.index == b.open?.index && a.open?.nameWidth == b.open?.nameWidth
    }

    /// Yuvanın sağ kenarının satırın sağına uzaklığı.
    private func home(_ index: Int) -> CGFloat {
        CGFloat(count - 1 - index + (hasPlus ? 1 : 0)) * Self.pitch
    }

    func trailing(_ index: Int) -> CGFloat {
        guard let open, index < open.index else { return home(index) }
        return home(index) + open.nameWidth
    }

    func width(_ index: Int) -> CGFloat {
        open?.index == index ? Self.pitch + (open?.nameWidth ?? 0) : Self.pitch
    }

    /// İmlecin durduğu yuva. Kaymış topların görünen yerine değil yuvalara bakılır; imleç sola giderken sıradaki top
    /// yuvasına, yani imlecin altına döner.
    func slot(at x: CGFloat, rowWidth: CGFloat) -> Int? {
        let fromRight = rowWidth - x - (hasPlus ? Self.pitch : 0)
        guard fromRight >= 0 else { return nil }
        let index = count - 1 - Int(fromRight / Self.pitch)
        return (0..<count).contains(index) ? index : nil
    }
}
