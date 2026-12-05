//
//  RowSwipeTracker.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Satırı trackpad'de iki parmakla yatay kaydırmayı izler (SwiftUI'nin sürükleme hareketi sadece
/// tıklayıp sürüklemeyi yakalar). Eşiği geçip bırakınca `onSwipe` çağrılır, satır yerine döner.
/// Dikey kaydırma olaylarına dokunulmaz; liste normal kayar.
@Observable
final class RowSwipeTracker {
    static let threshold: CGFloat = 50
    private static let maxOffset: CGFloat = 70

    private(set) var trackedID: UUID?
    private(set) var offset: CGFloat = 0

    @ObservationIgnored private var hoveredID: UUID?
    @ObservationIgnored private var isTracking = false
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var onSwipe: ((UUID) -> Void)?

    func start(onSwipe: @escaping (UUID) -> Void) {
        self.onSwipe = onSwipe
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            // NSEvent ana aktöre taşınamaz (Sendable değil); gereken değerler önce kopyalanır.
            let sample = ScrollSample(event)
            let consumed = MainActor.assumeIsolated { self?.handle(sample) ?? false }
            return consumed ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        reset()
    }

    func hover(_ id: UUID, isInside: Bool) {
        if isInside {
            hoveredID = id
        } else if hoveredID == id {
            hoveredID = nil
        }
    }

    /// `true`: olay yatay kaydırmaydı ve burada tüketildi.
    private func handle(_ event: ScrollSample) -> Bool {
        // Bırakınca gelen ivme (momentum) olayları kaydırma sürerken yutulur.
        if event.isMomentum { return isTracking }
        guard event.isPrecise else { return false }

        switch event.phase {
        case .began:
            guard let hoveredID, abs(event.deltaX) > abs(event.deltaY) else { return false }
            isTracking = true
            trackedID = hoveredID
            offset = event.deltaX
            return true
        case .changed:
            guard isTracking else { return false }
            offset = min(max(offset + event.deltaX, -Self.maxOffset), Self.maxOffset)
            return true
        case .ended, .cancelled:
            guard isTracking else { return false }
            if abs(offset) >= Self.threshold, let trackedID { onSwipe?(trackedID) }
            withAnimation(.snappy) { reset() }
            return true
        default:
            return isTracking
        }
    }

    private func reset() {
        isTracking = false
        offset = 0
        trackedID = nil
    }
}

extension View {
    /// Satırı kaydırılabilir yapar: kayar, arkada "sıraya ekle" işareti belirir (eşiği geçince yeşil).
    /// Arama sonuçları ve çalma listesi şarkıları aynı görünümü kullanır.
    func queueSwipe(_ id: UUID, tracker: RowSwipeTracker) -> some View {
        let offset = tracker.trackedID == id ? tracker.offset : 0
        return self
            .offset(x: offset)
            .background(alignment: offset > 0 ? .leading : .trailing) {
                if offset != 0 {
                    Image(systemName: "text.line.last.and.arrowtriangle.forward")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(abs(offset) >= RowSwipeTracker.threshold ? .green : .secondary)
                        .padding(.horizontal, 8)
                }
            }
            .onHover { tracker.hover(id, isInside: $0) }
    }
}

/// Kaydırma olayının ihtiyaç duyulan kısmı (ana aktöre güvenle taşınabilir kopya).
private nonisolated struct ScrollSample: Sendable {
    enum Phase: Sendable { case began, changed, ended, cancelled, other }

    let phase: Phase
    let isMomentum: Bool
    let isPrecise: Bool
    let deltaX: CGFloat
    let deltaY: CGFloat

    init(_ event: NSEvent) {
        phase = switch event.phase {
        case .began: .began
        case .changed: .changed
        case .ended: .ended
        case .cancelled: .cancelled
        default: .other
        }
        isMomentum = event.momentumPhase != []
        isPrecise = event.hasPreciseScrollingDeltas
        deltaX = event.scrollingDeltaX
        deltaY = event.scrollingDeltaY
    }
}
