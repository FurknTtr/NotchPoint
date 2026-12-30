//
//  CardSwipe.swift
//  NotchPoint
//

import SwiftUI

extension View {
    /// Kart sola kayar, arkasında çöp kutusu belirir (eşiği geçince kırmızı), bırakınca kalkar. Trackpad'i
    /// olmayanlar için aynı iş sağ tıkta da var. `slidesIn`: belirirken ve kalkarken soldan kayar.
    func cardSwipe(_ id: AgentThread.ID, tracker: RowSwipeTracker<AgentThread.ID>, slidesIn: Bool = true,
                   remove: @escaping () -> Void) -> some View {
        let offset = tracker.trackedID == id ? tracker.offset : 0
        return self
            .offset(x: offset)
            .background(alignment: .trailing) {
                if offset != 0 {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(abs(offset) >= tracker.threshold ? .red : .white.opacity(0.5))
                        .padding(.horizontal, 16)
                }
            }
            .onHover { tracker.hover(id, isInside: $0) }
            // Sohbet okunurken satır yok; yana kaydırma görünmeyen satırı kaldırmasın.
            .onDisappear { tracker.hover(id, isInside: false) }
            .contextMenu { Button(loc("Kartı kaldır"), systemImage: "trash", action: remove) }
            .transition(slidesIn ? .move(edge: .leading).combined(with: .opacity) : .opacity)
    }
}
