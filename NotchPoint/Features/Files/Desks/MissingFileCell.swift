//
//  MissingFileCell.swift
//  NotchPoint
//

import SwiftUI

/// Desk'te asıl dosyası bulunamayan (silinmiş ya da diski takılı olmayan) öğe: soluk durur, imleç gelince × ile
/// desk'ten çıkarılır. Kendiliğinden silinmez; disk takılınca dosya geri gelebilir.
struct MissingFileCell: View {
    let name: String
    let onRemove: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: "questionmark.folder")
                .font(.system(size: 22, weight: .light))
                .frame(width: FileCell.thumbnailSize, height: FileCell.thumbnailSize)
            Text(name)
                .font(.system(size: 9))
                .lineLimit(1)
                .truncationMode(.middle)
            Text(loc("bulunamadı"))
                .font(.system(size: 8))
                .lineLimit(1)
        }
        .foregroundStyle(.white.opacity(0.35))
        .padding(FileCell.inset)
        .frame(width: FileCell.size.width, height: FileCell.size.height)
        .overlay(alignment: .topTrailing) {
            if isHovering {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color(white: 0.35))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(loc("Desk'ten Çıkar"))
                .transition(.opacity)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .contextMenu {
            Button(loc("Desk'ten Çıkar"), action: onRemove)
        }
    }
}
