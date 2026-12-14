//
//  ClipboardDrag.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Pano kartından sürüklenen dosya (gerçek dosya adresi; Finder'a bırakınca kopyalanır).
nonisolated struct ClipboardDragFile: Identifiable {
    let id: UUID
    let url: URL
}

/// Seçilen kartları birlikte sürükleme AppKit ile yapılıyor (SwiftUI'nin çoklu sürüklemesi macOS 26 ister,
/// bu yol macOS 15'te de çalışır). Seçili bir karttan sürükleme başlayınca SwiftUI'ye gitmeden yakalanır
/// ve bütün seçilenler tek sürüklemede gider. Seçili olmayan kart eskisi gibi tek başına sürüklenir.
extension View {
    /// Kartların ızgarası: sürüklenen kart `selection` içindeyse hepsi birlikte gider.
    func clipboardDragContainer(selection: [UUID], file: @escaping (UUID) -> ClipboardDragFile?) -> some View {
        background(ClipboardMultiDragMonitor(selection: selection, file: file))
    }

    /// Tek kart: kendi dosyasını verir; çoklu sürükleme için yerini de bildirir.
    func clipboardDraggable(id: UUID, file: @escaping (UUID) -> ClipboardDragFile?) -> some View {
        background(ClipboardDragAnchor(id: id))
            .onDrag {
                guard let url = file(id)?.url else { return NSItemProvider() }
                return NSItemProvider(object: url as NSURL)
            }
    }
}

// MARK: - Kart yerleri

/// Kartın arkasındaki görünmez AppKit görünümü: kartın penceredeki yerini bilir, sürüklemenin kaynağı olur.
/// Tıklamaları hiç almaz (`hitTest` boş), SwiftUI'nin tık/sağ tık/üzerine gelme davranışı aynen kalır.
private struct ClipboardDragAnchor: NSViewRepresentable {
    let id: UUID

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.id = id
        return view
    }

    func updateNSView(_ view: AnchorView, context: Context) {
        view.id = id
    }

    static func dismantleNSView(_ view: AnchorView, coordinator: ()) {
        view.id = nil
    }

    final class AnchorView: NSView, NSDraggingSource {
        /// Izgaradaki kartlar (aynı anda tek pano sekmesi var).
        static let all = NSHashTable<AnchorView>.weakObjects()

        var id: UUID? {
            didSet {
                if id == nil { Self.all.remove(self) } else { Self.all.add(self) }
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        /// Pencere içinde fiilen görünen kısmı (kaydırılmış ızgarada kesilen yer sayılmaz).
        func contains(windowPoint: NSPoint) -> Bool {
            let visible = visibleRect
            guard !visible.isEmpty else { return false }
            return convert(visible, to: nil).contains(windowPoint)
        }

        func draggingSession(
            _ session: NSDraggingSession,
            sourceOperationMaskFor context: NSDraggingContext
        ) -> NSDragOperation {
            .copy
        }
    }
}

// MARK: - Çoklu sürükleme

/// Izgaranın arkasında durur; seçim varken pencerenin fare olaylarını dinler.
private struct ClipboardMultiDragMonitor: NSViewRepresentable {
    let selection: [UUID]
    let file: (UUID) -> ClipboardDragFile?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = PassthroughView()
        context.coordinator.start()
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.selection = selection
        context.coordinator.file = file
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    private final class PassthroughView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    final class Coordinator {
        var selection: [UUID] = []
        var file: (UUID) -> ClipboardDragFile? = { _ in nil }

        private var monitor: Any?
        /// Fareye seçili bir kartın üstünde basıldı: (kart, basılan yer).
        private var press: (anchor: ClipboardDragAnchor.AnchorView, location: NSPoint)?
        private var hasStarted = false

        /// SwiftUI'nin sürükleme eşiğinden önce davranmak için küçük tutuldu.
        private static let dragThreshold: CGFloat = 3

        func start() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
            ) { [weak self] event in
                let consumed = MainActor.assumeIsolated { self?.consumes(event) ?? false }
                return consumed ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            press = nil
        }

        /// `true`: olay SwiftUI'ye gitmez.
        private func consumes(_ event: NSEvent) -> Bool {
            switch event.type {
            case .leftMouseDown:
                press = nil
                hasStarted = false
                guard selection.count > 1, let anchor = selectedAnchor(at: event) else { return false }
                press = (anchor, event.locationInWindow)
                return false

            case .leftMouseDragged:
                // Seçili karttan başlayan sürükleme SwiftUI'ye hiç gitmez (yoksa tek kartlık sürükleme başlatırdı).
                guard let press else { return false }
                if !hasStarted, distance(press.location, event.locationInWindow) >= Self.dragThreshold {
                    hasStarted = true
                    beginDrag(from: press.anchor, event: event)
                }
                return true

            case .leftMouseUp:
                press = nil
                hasStarted = false
                return false

            default:
                return false
            }
        }

        private func selectedAnchor(at event: NSEvent) -> ClipboardDragAnchor.AnchorView? {
            ClipboardDragAnchor.AnchorView.all.allObjects.first { anchor in
                guard let id = anchor.id, selection.contains(id), anchor.window === event.window else { return false }
                return anchor.contains(windowPoint: event.locationInWindow)
            }
        }

        private func beginDrag(from anchor: ClipboardDragAnchor.AnchorView, event: NSEvent) {
            // Tutulan kart önde, diğerleri seçim sırasıyla arkasında.
            var ids = selection
            if let pressed = anchor.id, let index = ids.firstIndex(of: pressed) {
                ids.remove(at: index)
                ids.insert(pressed, at: 0)
            }
            let urls = ids.compactMap { file($0)?.url }
            guard !urls.isEmpty else { return }

            let cursor = anchor.convert(event.locationInWindow, from: nil)
            let side: CGFloat = 64
            let items = urls.enumerated().map { index, url in
                let item = NSDraggingItem(pasteboardWriter: url as NSURL)
                // Arkadakiler biraz kaymış bir deste gibi görünür.
                let offset = CGFloat(min(index, 4)) * 4
                let frame = NSRect(
                    x: cursor.x - side / 2 + offset,
                    y: cursor.y - side / 2 - offset,
                    width: side,
                    height: side
                )
                item.setDraggingFrame(frame, contents: Self.preview(for: url, side: side))
                return item
            }
            let session = anchor.beginDraggingSession(with: items, event: event, source: anchor)
            session.draggingFormation = .stack
            session.animatesToStartingPositionsOnCancelOrFail = true
        }

        /// Görselin kendisi (küçük), değilse dosya simgesi.
        private static func preview(for url: URL, side: CGFloat) -> NSImage {
            if let image = NSImage(contentsOf: url), image.isValid {
                return thumbnail(of: image, side: side)
            }
            return NSWorkspace.shared.icon(forFile: url.path)
        }

        private static func thumbnail(of image: NSImage, side: CGFloat) -> NSImage {
            let size = image.size
            guard size.width > 0, size.height > 0 else { return image }
            let scale = side / max(size.width, size.height)
            let target = NSSize(width: size.width * scale, height: size.height * scale)
            return NSImage(size: target, flipped: false) { rect in
                image.draw(in: rect)
                return true
            }
        }

        private func distance(_ a: NSPoint, _ b: NSPoint) -> CGFloat {
            hypot(a.x - b.x, a.y - b.y)
        }
    }
}
