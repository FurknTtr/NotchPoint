//
//  FileCell.swift
//  NotchPoint
//

import SwiftUI

/// Desk'teki tek dosya hücresi: küçük resim + isim. Yarım desk'e yan yana üç tane sığacak kadar küçük.
struct FileCell: View {
    let item: FileItem
    let isSelected: Bool

    static let size = CGSize(width: 51, height: 66)
    static let thumbnailSize: CGFloat = 34
    static let inset: CGFloat = 3

    var body: some View {
        VStack(spacing: 3) {
            FileThumbnail(item: item, size: Self.thumbnailSize)

            Text(item.name)
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(Self.inset)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? .white.opacity(0.16) : .clear)
        )
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .help(item.name)
    }
}

/// Desk ızgarasının ölçüsü: desk'in açılıp daralma animasyonu bitince alacağı genişlikten hesaplanır.
/// Genişliğe uyan ızgara (`.adaptive`) animasyon boyunca her karede yeniden diziliyor, sütun her düştüğünde
/// hücreler geri sıçrıyordu (titreme). Böyle bir kez dizilir, sonra sadece çerçeve kayar.
struct DeskGridMetrics: Equatable {
    static let spacing: CGFloat = 4
    static let padding: CGFloat = 4

    let columns: Int
    let cellWidth: CGFloat

    init(paneWidth: CGFloat) {
        let width = max(paneWidth - Self.padding * 2, FileCell.size.width)
        columns = max(1, Int((width + Self.spacing) / (FileCell.size.width + Self.spacing)))
        cellWidth = (width + Self.spacing) / CGFloat(columns) - Self.spacing
    }

    var gridItems: [GridItem] {
        Array(repeating: GridItem(.fixed(cellWidth), spacing: Self.spacing), count: columns)
    }
}
