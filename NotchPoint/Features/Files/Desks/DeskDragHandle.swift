//
//  DeskDragHandle.swift
//  NotchPoint
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Desk'in başlığından tutunca içindeki her şeyi birlikte sürükler. SwiftUI'de çoklu sürükleme macOS 26 istiyor;
/// başlıkta tek bir tutamak olduğu için her sürümde AppKit ile.
///
/// Uygulamalara dosya adresleri gider (kopyalanır, yerinden oynamaz); başka bir desk'e bırakılırsa kısayollar taşınır.
struct DeskDragHandle: NSViewRepresentable {
    let deskID: UUID
    let items: [DeskItem]
    /// Sürüklemeden tıklama.
    let click: () -> Void

    func makeNSView(context: Context) -> HandleView { HandleView() }

    func updateNSView(_ view: HandleView, context: Context) {
        view.deskID = deskID
        view.items = items
        view.click = click
    }

    final class HandleView: NSView, NSDraggingSource {
        var deskID = UUID()
        var items: [DeskItem] = []
        var click: () -> Void = {}
        private var press: NSPoint?

        private static let threshold: CGFloat = 4
        private static let iconSide: CGFloat = 48

        /// Panel öne gelmemiş olsa da ilk basışta sürüklenebilsin.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        /// Sadece sol tuşu alır; sağ tık menüsü ve üzerine gelme SwiftUI'de kalır.
        override func hitTest(_ point: NSPoint) -> NSView? {
            switch NSApp.currentEvent?.type {
            case .leftMouseDown, .leftMouseDragged, .leftMouseUp: super.hitTest(point)
            default: nil
            }
        }

        override func mouseDown(with event: NSEvent) { press = event.locationInWindow }
        override func mouseUp(with event: NSEvent) {
            if press != nil { click() }
            press = nil
        }

        override func mouseDragged(with event: NSEvent) {
            guard let press, hypot(event.locationInWindow.x - press.x, event.locationInWindow.y - press.y) >= Self.threshold
            else { return }
            self.press = nil

            let dragged = draggingItems(at: convert(event.locationInWindow, from: nil))
            guard !dragged.isEmpty else { return }
            DeskFileDrag.shared.begin()
            let session = beginDraggingSession(with: dragged, event: event, source: self)
            session.draggingFormation = .stack
            session.animatesToStartingPositionsOnCancelOrFail = true
        }

        /// Silinmiş dosyalar atlanır. Arkadakiler biraz kaymış bir deste gibi görünür.
        func draggingItems(at cursor: NSPoint) -> [NSDraggingItem] {
            items.compactMap { item in item.file.map { (item.entryID, $0.url) } }
                .enumerated()
                .map { index, entry in
                    let item = NSDraggingItem(pasteboardWriter: pasteboardItem(entryID: entry.0, url: entry.1))
                    let offset = CGFloat(min(index, 4)) * 4
                    item.setDraggingFrame(
                        NSRect(
                            x: cursor.x - Self.iconSide / 2 + offset, y: cursor.y - Self.iconSide / 2 - offset,
                            width: Self.iconSide, height: Self.iconSide
                        ),
                        contents: NSWorkspace.shared.icon(forFile: entry.1.path(percentEncoded: false))
                    )
                    return item
                }
        }

        private func pasteboardItem(entryID: UUID, url: URL) -> NSPasteboardItem {
            let item = NSPasteboardItem()
            if let payload = try? JSONEncoder().encode(DeskDragPayload(deskID: deskID, entryID: entryID)) {
                item.setData(payload, forType: .init(UTType.deskEntry.identifier))
            }
            item.setString(url.absoluteString, forType: .fileURL)
            return item
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            .copy
        }
    }
}
