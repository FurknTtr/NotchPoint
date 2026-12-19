//
//  FileCell.swift
//  NotchPoint
//

import SwiftUI

/// Izgaradaki tek dosya hücresi: küçük resim + isim.
struct FileCell: View {
    let item: FileItem
    let isSelected: Bool

    static let size = CGSize(width: 78, height: 84)

    /// Bu genişliğe sığan sütun sayısı (uyarlanan ızgarayla aynı hesap; klavyede ↑↓ için).
    static func columns(in width: CGFloat, spacing: CGFloat) -> Int {
        max(1, Int((width + spacing) / (size.width + spacing)))
    }

    var body: some View {
        VStack(spacing: 4) {
            FileThumbnail(item: item, size: 46)

            Text(item.name)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(4)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? .white.opacity(0.16) : .clear)
        )
        .contentShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// Klasör içeriği ızgarası. Klavye ile gezinme için sütun sayısını dışarı bildirir.
struct FileGrid: View {
    let items: [FileItem]
    let selection: URL?
    let actions: FileActions
    let onColumnsChange: (Int) -> Void

    private let spacing: CGFloat = 6

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: FileCell.size.width), spacing: spacing)],
                    spacing: spacing
                ) {
                    ForEach(items) { item in
                        FileCell(item: item, isSelected: selection == item.url)
                            .id(item.url)
                            .fileInteractions(item, actions: actions)
                    }
                }
            }
            .scrollIndicators(.never)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                onColumnsChange(FileCell.columns(in: width, spacing: spacing))
            }
            .onChange(of: selection) { _, url in
                guard let url, items.contains(where: { $0.url == url }) else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(url) }
            }
        }
    }
}
