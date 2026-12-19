//
//  ClipboardDrag.swift
//  NotchPoint
//

import SwiftUI

/// Pano kartından sürüklenen dosya (gerçek dosya adresi; Finder'a bırakınca kopyalanır).
nonisolated struct ClipboardDragFile: Transferable, Identifiable {
    let id: UUID
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: \.url)
    }
}

/// Seçilen kartları birlikte sürükleme. Hangi yolun kullanılacağı sadece burada seçilir: macOS 26'dan itibaren
/// SwiftUI'ninki (ModernDrag), öncesinde bizimki (LegacyDrag). İkisi aynı anda çalışmaz, birbirini bilmez.
extension View {
    /// Kartların ızgarası: sürüklenen kart `selection` içindeyse hepsi birlikte gider.
    @ViewBuilder
    func clipboardDragContainer(selection: [UUID], file: @escaping (UUID) -> ClipboardDragFile?) -> some View {
        if #available(macOS 26, *) {
            modernDragContainer(selection: selection, file: file)
        } else {
            legacyDragContainer(selection: selection, file: file)
        }
    }

    @ViewBuilder
    func clipboardDraggable(id: UUID, file: @escaping (UUID) -> ClipboardDragFile?) -> some View {
        if #available(macOS 26, *) {
            modernDraggable(id: id)
        } else {
            legacyDraggable(id: id, file: file)
        }
    }
}
