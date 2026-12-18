//
//  RowSwipeTracker.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Satırı trackpad'de iki parmakla yatay kaydırmayı izler (SwiftUI'nin sürükleme hareketi sadece
/// tıklayıp sürüklemeyi yakalar). Eşiği geçip bırakınca `onSwipe` çağrılır, satır yerine döner.
/// Dikey kaydırma olaylarına dokunulmaz; liste normal kayar. Müzik'te sıraya ekleme, AI'da kartı kaldırma.
@Observable
final class RowSwipeTracker<ID: Hashable> {
    let threshold: CGFloat
    @ObservationIgnored private let maxOffset: CGFloat
    /// Sadece sola kayar.
    @ObservationIgnored private let leftOnly: Bool

    private(set) var trackedID: ID?
    private(set) var offset: CGFloat = 0

    @ObservationIgnored private var hoveredID: ID?
    /// İmleç kendisi yana kayan bir şeyin (kod satırı) üstünde: satır kaymaz, o kayar.
    @ObservationIgnored var isPaused = false
    @ObservationIgnored private var isTracking = false
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var onSwipe: ((ID) -> Void)?

    init(threshold: CGFloat = 50, maxOffset: CGFloat = 70, leftOnly: Bool = false) {
        self.threshold = threshold
        self.maxOffset = maxOffset
        self.leftOnly = leftOnly
    }

    func start(onSwipe: @escaping (ID) -> Void) {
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
        hoveredID = nil
        isPaused = false
        reset()
    }

    func hover(_ id: ID, isInside: Bool) {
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
            guard let hoveredID, !isPaused, abs(event.deltaX) > abs(event.deltaY) else { return false }
            isTracking = true
            trackedID = hoveredID
            offset = clamped(event.deltaX)
            return true
        case .changed:
            guard isTracking else { return false }
            offset = clamped(offset + event.deltaX)
            return true
        case .ended, .cancelled:
            guard isTracking else { return false }
            if abs(offset) >= threshold, let trackedID { onSwipe?(trackedID) }
            withAnimation(.snappy) { reset() }
            return true
        default:
            return isTracking
        }
    }

    private func clamped(_ value: CGFloat) -> CGFloat {
        min(max(value, -maxOffset), leftOnly ? 0 : maxOffset)
    }

    private func reset() {
        isTracking = false
        offset = 0
        trackedID = nil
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
