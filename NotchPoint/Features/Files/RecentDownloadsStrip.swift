//
//  RecentDownloadsStrip.swift
//  NotchPoint
//

import SwiftUI

/// Panelin altındaki "Son indirilenler" şeridi: hızlıca tutup sürüklemek için.
struct RecentDownloadsStrip: View {
    let items: [FileItem]
    let selection: URL?
    let actions: FileActions

    var body: some View {
        HStack(spacing: 8) {
            Label(loc("Son"), systemImage: "arrow.down.circle")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .help(loc("Son indirilenler"))
                .fixedSize()

            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(items) { item in
                        chip(for: item)
                            .fileInteractions(item, actions: actions)
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .frame(height: 32)
    }

    private func chip(for item: FileItem) -> some View {
        HStack(spacing: 6) {
            FileThumbnail(item: item, size: 20)
            Text(item.name)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 110, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(.white.opacity(selection == item.url ? 0.18 : 0.07))
        )
        .contentShape(RoundedRectangle(cornerRadius: 7))
        .help(item.name)
    }
}
