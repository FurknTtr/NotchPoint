//
//  NewFileDragSource.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Renkli dosyanın üstündeki görünmez tutamak: basınca Masaüstü'nde oluşturur, sürükleyince gerçek bir dosya verir.
///
/// AppKit ile, çünkü taşımaya izin vermek gerekiyor; SwiftUI'nin sürüklemesi yalnızca kopya verir ve geçici kopya bırakır.
struct NewFileDragSource: NSViewRepresentable {
    let kind: NewFileKind
    let model: NewFiles
    let onClick: () -> Void

    func makeNSView(context: Context) -> SourceView { SourceView() }

    func updateNSView(_ view: SourceView, context: Context) { view.source = self }

    final class SourceView: NSView, NSDraggingSource {
        var source: NewFileDragSource?
        private var press: NSPoint?
        private var staged: URL?

        private static let threshold: CGFloat = 4

        /// Hap öne gelmemiş olsa da ilk basışta sürüklenebilsin.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        /// Sadece sol tuşu alır; üzerine gelme SwiftUI'de kalır.
        override func hitTest(_ point: NSPoint) -> NSView? {
            switch NSApp.currentEvent?.type {
            case .leftMouseDown, .leftMouseDragged, .leftMouseUp: super.hitTest(point)
            default: nil
            }
        }

        override func mouseDown(with event: NSEvent) { press = event.locationInWindow }

        override func mouseUp(with event: NSEvent) {
            if press != nil { source?.onClick() }
            press = nil
        }

        override func mouseDragged(with event: NSEvent) {
            guard let press, let source,
                  hypot(event.locationInWindow.x - press.x, event.locationInWindow.y - press.y) >= Self.threshold else { return }
            self.press = nil
            guard let url = source.model.beginDrag(source.kind) else { return }
            staged = url
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let renderer = ImageRenderer(content: NewFileTile(kind: source.kind))
            renderer.scale = window?.backingScaleFactor ?? 2
            item.setDraggingFrame(bounds, contents: renderer.nsImage)
            let session = beginDraggingSession(with: [item], event: event, source: self)
            // Bir yere bırakılmazsa yerine döner.
            session.animatesToStartingPositionsOnCancelOrFail = true
        }

        /// Dışarıda Finder aynı diskte taşır, yalnızca okuyan uygulamalar kopyayı seçer. Kendi pencerelerimize bırakılmaz.
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? [.move, .copy, .generic] : []
        }

        func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
            source?.model.onDragMove?(screenPoint)
        }

        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            if let staged { source?.model.endDrag(staged, operation: operation) }
            staged = nil
        }
    }
}
