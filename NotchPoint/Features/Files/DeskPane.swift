//
//  DeskPane.swift
//  NotchPoint
//

import SwiftUI
import UniformTypeIdentifiers

/// Bir desk'in içeriği. Üzerine dosya bırakılınca kısayolu eklenir (kopyalanmaz);
/// başka bir desk'ten bırakılan öğe ise taşınır.
/// Dosyalar dışarı her yere sürüklenebilir; klasörler sadece desk'ler arasında taşınır.
/// Panel içinde desk'ten klasöre aktarım yoktur.
struct DeskPane: View {
    @Environment(FilesBrowser.self) private var browser

    let deskID: UUID
    let selection: URL?
    let actions: FileActions
    let emptyHint: String
    /// İki desk yan yana açıkken hangisinin hangisi olduğunu göstermek için.
    var title: String? = nil

    @State private var isDropTargeted = false

    private let spacing: CGFloat = 6

    var body: some View {
        let items = browser.desks.items(in: deskID)

        VStack(alignment: .leading, spacing: 2) {
            if let title {
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.top, 5)
            }

            if items.isEmpty {
                FilesEmptyState(symbol: "tray", text: emptyHint)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: FileCell.size.width), spacing: spacing)],
                        spacing: spacing
                    ) {
                        ForEach(items) { item in
                            cell(for: item)
                        }
                    }
                    .padding(4)
                }
                .scrollIndicators(.never)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(.white.opacity(isDropTargeted ? 0.08 : 0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isDropTargeted ? Color.accentColor : .white.opacity(0.08),
                    style: StrokeStyle(lineWidth: 1, dash: isDropTargeted ? [] : [4, 3])
                )
        )
        .dropDestination(for: DeskDropItem.self) { items, _ in
            DeskDrag.handleDrop(items, into: deskID, store: browser.desks)
            return !items.isEmpty
        } isTargeted: { isDropTargeted = $0 }
        // Dosyalar arada taşınmış olabilir; desk her açıldığında konumları tazele.
        .task(id: deskID) {
            browser.desks.refresh(deskID)
        }
    }

    @ViewBuilder
    private func cell(for item: DeskItem) -> some View {
        if let file = item.file {
            FileCell(item: file, isSelected: selection == file.url)
                .fileInteractions(file, actions: dragActions(for: item.entryID))
        } else {
            missingCell(item)
        }
    }

    private func dragActions(for entryID: UUID) -> FileActions {
        var cellActions = actions
        cellActions.dragProvider = { [deskID] file in
            DeskDrag.provider(for: file, entryID: entryID, deskID: deskID)
        }
        return cellActions
    }

    /// Asıl dosya silinmiş: soluk gösterilir, sadece kısayol kaldırılabilir.
    private func missingCell(_ item: DeskItem) -> some View {
        VStack(spacing: 4) {
            Image(systemName: "questionmark.folder")
                .font(.system(size: 28, weight: .light))
                .frame(width: 46, height: 46)
            Text(item.name)
                .font(.system(size: 10))
                .lineLimit(1)
                .truncationMode(.middle)
            Text("bulunamadı")
                .font(.system(size: 9))
        }
        .foregroundStyle(.white.opacity(0.35))
        .padding(4)
        .frame(width: FileCell.size.width, height: FileCell.size.height)
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .contextMenu {
            Button("Desk'ten Kaldır") {
                browser.desks.remove(entryID: item.entryID, from: deskID)
            }
        }
    }
}
