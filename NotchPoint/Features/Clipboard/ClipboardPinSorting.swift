//
//  ClipboardPinSorting.swift
//  NotchPoint
//

import SwiftUI

/// İğneliler görünümünde sıralama: kart başka bir iğnelinin üstüne bırakılınca onun yerine geçer. Sürükleme aynı
/// (dosya) sürükleme; panelin dışına bırakılırsa eskisi gibi dosya olarak gider.
extension View {
    @ViewBuilder
    func sortsPins(_ isEnabled: Bool, onto target: ClipboardItem.ID) -> some View {
        if isEnabled {
            modifier(PinSortTarget(target: target))
        } else {
            self
        }
    }
}

private struct PinSortTarget: ViewModifier {
    let target: ClipboardItem.ID
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .opacity(isTargeted ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .dropDestination(for: URL.self) { urls, _ in
                ClipboardStore.shared.movePins(urls.compactMap(PinOrder.itemID), onto: target)
            } isTargeted: { isTargeted = $0 }
    }
}

nonisolated enum PinOrder {
    /// Panodan sürüklenen dosya öğenin kendi klasöründe durur (`Clipboard/<öğe kimliği>/…`). Dışarıdan gelen dosyada `nil`.
    static func itemID(of url: URL) -> ClipboardItem.ID? {
        let parts = url.pathComponents
        guard let index = parts.lastIndex(of: "Clipboard"), parts.indices.contains(index + 1) else { return nil }
        return UUID(uuidString: parts[index + 1])
    }

    /// Taşınanlar hedefin yerine geçer: öne alınıyorsa hedefin önüne, geriye alınıyorsa arkasına. Değişmezse `nil`.
    static func moving(_ moved: [UUID], onto target: UUID, in order: [UUID]) -> [UUID]? {
        let moved = moved.filter(order.contains)
        guard let first = moved.first, !moved.contains(target),
              let from = order.firstIndex(of: first), let to = order.firstIndex(of: target) else { return nil }
        var result = order.filter { !moved.contains($0) }
        guard let index = result.firstIndex(of: target) else { return nil }
        result.insert(contentsOf: moved, at: from < to ? index + 1 : index)
        return result == order ? nil : result
    }
}
