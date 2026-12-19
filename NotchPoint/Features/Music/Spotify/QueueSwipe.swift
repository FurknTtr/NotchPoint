//
//  QueueSwipe.swift
//  NotchPoint
//

import SwiftUI

extension View {
    /// Satırı kaydırılabilir yapar: kayar, arkada "sıraya ekle" işareti belirir (eşiği geçince yeşil).
    /// Arama sonuçları ve çalma listesi şarkıları aynı görünümü kullanır.
    func queueSwipe(_ id: UUID, tracker: RowSwipeTracker<UUID>) -> some View {
        let offset = tracker.trackedID == id ? tracker.offset : 0
        return self
            .offset(x: offset)
            .background(alignment: offset > 0 ? .leading : .trailing) {
                if offset != 0 {
                    Image(systemName: "text.line.last.and.arrowtriangle.forward")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(abs(offset) >= tracker.threshold ? .green : .secondary)
                        .padding(.horizontal, 8)
                }
            }
            .onHover { tracker.hover(id, isInside: $0) }
    }
}
