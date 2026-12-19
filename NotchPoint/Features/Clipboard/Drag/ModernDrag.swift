//
//  ModernDrag.swift
//  NotchPoint
//

import SwiftUI

/// macOS 26 ve sonrası: seçilen kartları birlikte sürükleme SwiftUI'nin kendi sürükleme kabıyla.
@available(macOS 26, *)
extension View {
    func modernDragContainer(selection: [UUID], file: @escaping (UUID) -> ClipboardDragFile?) -> some View {
        dragContainer(for: ClipboardDragFile.self) { ids in ids.compactMap(file) }
            .dragContainerSelection(selection)
            .dragPreviewsFormation(.stack)
    }

    /// Dosyayı ızgaranın kabı verir.
    func modernDraggable(id: UUID) -> some View {
        draggable(containerItemID: id)
    }
}
