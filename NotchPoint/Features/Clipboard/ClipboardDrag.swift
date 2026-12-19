//
//  ClipboardDrag.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Pano kartından sürüklenen dosya (gerçek dosya adresi; Finder'a bırakınca kopyalanır).
nonisolated struct ClipboardDragFile: Transferable, Identifiable {
    let id: UUID
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: \.url)
    }
}

/// Seçilen kartları birlikte sürükleme SwiftUI'nin sürükleme kabıyla yapılıyor; o da macOS 26 ister.
/// Daha eski sürümlerde her kart tek başına sürüklenir (seçim yine AI'a sormak için çalışır).
extension View {
    /// Kartların ızgarası: sürüklenen kart `selection` içindeyse hepsi birlikte gider.
    @ViewBuilder
    func clipboardDragContainer(selection: [UUID], file: @escaping (UUID) -> ClipboardDragFile?) -> some View {
        if #available(macOS 26, *) {
            self
                .dragContainer(for: ClipboardDragFile.self) { ids in ids.compactMap(file) }
                .dragContainerSelection(selection)
                .dragPreviewsFormation(.stack)
        } else {
            self
        }
    }

    /// Tek kart: macOS 26'da dosyayı ızgaranın kabı verir, öncesinde kart kendisi verir.
    @ViewBuilder
    func clipboardDraggable(id: UUID, file: @escaping (UUID) -> ClipboardDragFile?) -> some View {
        if #available(macOS 26, *) {
            draggable(containerItemID: id)
        } else {
            onDrag {
                guard let url = file(id)?.url else { return NSItemProvider() }
                return NSItemProvider(object: url as NSURL)
            }
        }
    }
}
