//
//  DeskArea.swift
//  NotchPoint
//

import SwiftUI

/// Desk'lerin alanı: bir ya da yan yana iki desk. Hep ekrandadır, soldaki listeden buraya sürüklenir.
struct DeskArea: View {
    @Environment(FilesBrowser.self) private var browser

    /// Verilen desk'te seçili dosya.
    let selection: (UUID) -> URL?
    let actions: (UUID) -> FileActions
    let metrics: DeskGridMetrics

    static let spacing: CGFloat = 8

    /// Yan yana `count` desk'in her birinin genişliği.
    static func paneWidth(in width: CGFloat, count: Int) -> CGFloat {
        let count = CGFloat(max(count, 1))
        return (width - spacing * (count - 1)) / count
    }

    private var store: DeskStore { browser.desks }

    var body: some View {
        HStack(spacing: Self.spacing) {
            ForEach(store.panes.shown.compactMap(store.desk)) { desk in
                VStack(spacing: 4) {
                    header(of: desk)
                    DeskPane(
                        deskID: desk.id,
                        selection: selection(desk.id),
                        actions: actions(desk.id),
                        emptyHint: loc("Buraya dosya sürükle"),
                        metrics: metrics
                    )
                }
                .transition(.opacity)
            }

            if store.desks.isEmpty {
                FilesEmptyState(symbol: "tray", text: loc("Dosyaları toplamak için + ile desk oluştur"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func header(of desk: Desk) -> some View {
        HStack(spacing: 5) {
            Text(desk.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
            if !desk.entries.isEmpty {
                Text(desk.entries.count == 1 ? loc("1 öge") : loc("\(desk.entries.count) öge"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.blue)
                    .lineLimit(1)
                    .fixedSize()
            }
            Spacer(minLength: 4)
            if store.panes.shown.count > 1 {
                Button {
                    withAnimation(.snappy) { store.arrange { $0.close(desk.id) } }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(.white.opacity(0.1)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(loc("Desk'i kapat"))
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 20)
    }
}
