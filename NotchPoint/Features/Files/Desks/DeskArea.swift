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
    let drag: BubbleDrag
    @Binding var renamingID: UUID?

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
                DeskColumn(desk: desk, drag: drag, renamingID: $renamingID) {
                    DeskPane(
                        deskID: desk.id,
                        selection: selection(desk.id),
                        actions: actions(desk.id),
                        emptyHint: loc("Buraya dosya sürükle"),
                        metrics: metrics
                    )
                }
                // Desk değişirken eskisiyle yenisi üst üste görünmesin.
                .transition(.identity)
            }

            if store.desks.isEmpty {
                FilesEmptyState(symbol: "tray", text: loc("Dosyaları toplamak için + ile Desk oluştur"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Başlık ve dosyalar. Başlığın düğmeleri imleç buraya gelince görünür.
private struct DeskColumn<Content: View>: View {
    let desk: Desk
    let drag: BubbleDrag
    @Binding var renamingID: UUID?
    @ViewBuilder let content: Content

    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 4) {
            DeskHeader(desk: desk, drag: drag, isHovering: isHovering, renamingID: $renamingID)
            content
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
    }
}

/// Desk'in başlığı: adına tıklayınca değiştirilir, ⠿ veya addan tutunca hepsi birlikte sürüklenir. Boşta sadece adı
/// yazar; ⠿, zip, çöp ve (iki Desk açıkken) kapatma imleç gelince, çöp sürüklerken de görünür.
private struct DeskHeader: View {
    @Environment(FilesBrowser.self) private var browser
    let desk: Desk
    let drag: BubbleDrag
    let isHovering: Bool
    @Binding var renamingID: UUID?

    private var store: DeskStore { browser.desks }
    private var isSplit: Bool { store.panes.shown.count > 1 }
    /// Bu başlıktaki çöp bir şey soruyor: yazısına yer açılsın.
    private var isAsking: Bool { drag.deletion?.paneID == desk.id }
    private var isBusy: Bool { store.archiving.contains(desk.id) || store.archiveFailures.contains(desk.id) }
    /// Bir şey sürükleniyor: çöp görünsün.
    private var isDragging: Bool { drag.deskID != nil || DeskFileDrag.shared.isActive }

    var body: some View {
        HStack(spacing: 4) {
            if renamingID == desk.id {
                DeskNameField(desk: desk, renamingID: $renamingID)
            } else {
                title
            }

            Spacer(minLength: 4)

            if !desk.entries.isEmpty, !isAsking {
                archiveButton
                    .opacity(isHovering || isBusy ? 1 : 0)
            }
            DeskTrash(deskID: desk.id, drag: drag, showsTitle: !isSplit)
                // Tam 0 olunca bırakma yeri de kapanabilir.
                .opacity(isHovering || isDragging || isAsking ? 1 : 0.011)
            if isSplit {
                DeskHeaderButton(symbol: "xmark", help: loc("Kapat")) {
                    withAnimation(.snappy) { store.arrange { $0.close(desk.id) } }
                }
                .opacity(isHovering ? 1 : 0)
            }
        }
        .padding(.horizontal, 2)
        .frame(height: 24)
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .animation(.easeOut(duration: 0.12), value: isDragging)
        // İpucu yazısı aşağı taşıyor; dosyaların altında kalmasın.
        .zIndex(1)
    }

    private var title: some View {
        HStack(spacing: 5) {
            // Yeri hep ayrılı: görününce ad kaymasın.
            DragGrip()
                .opacity(isHovering && !desk.entries.isEmpty ? 1 : 0)
            DeskDot(desk: desk)
            Text(desk.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
        }
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .overlay { DeskDragHandle(deskID: desk.id, items: store.items(in: desk.id)) { renamingID = desk.id } }
        .quickHint(desk.entries.isEmpty ? loc("Tıkla: adını değiştir") : loc("Tıkla: adını değiştir · Sürükle: hepsi birlikte"), alignment: .leading)
    }

    @ViewBuilder
    private var archiveButton: some View {
        if store.archiving.contains(desk.id) {
            ProgressView()
                .controlSize(.small)
                .frame(width: DeskHeaderButton.height, height: DeskHeaderButton.height)
        } else {
            let failed = store.archiveFailures.contains(desk.id)
            DeskHeaderButton(
                symbol: failed ? "exclamationmark" : "doc.zipper",
                title: isSplit ? nil : loc("Zip'le"),
                help: failed ? loc("Zip oluşturulamadı") : loc("Hepsini zip'le (İndirilenler'e kaydedilir)")
            ) {
                Task { await store.archive(desk.id) }
            }
        }
    }
}

/// ⠿: buradan tutulup sürüklenebildiğini belli eder.
private struct DragGrip: View {
    var body: some View {
        VStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 2) {
                    ForEach(0..<2, id: \.self) { _ in Circle().frame(width: 2, height: 2) }
                }
            }
        }
        .foregroundStyle(.white.opacity(0.45))
    }
}
