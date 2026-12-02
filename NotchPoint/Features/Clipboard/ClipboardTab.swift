//
//  ClipboardTab.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Pano geçmişi, kart ızgarası. Tıkla: tekrar panoya kopyala. Sürükle: dosyası olanlar
/// (uzun metin, görselli metin, görsel) başka uygulamalara bırakılabilir.
/// Sağ tık: Kopyala / Çevir / Finder'da Göster / Sil. "Çevir" paneli ikiye böler.
struct ClipboardTab: View {
    private let store = ClipboardStore.shared

    @State private var justCopiedID: UUID?
    @State private var isConfirmingClear = false
    /// Çeviri ekranında açık olan kart; `nil` ise kart ızgarası.
    @State private var translatingItem: ClipboardItem?

    var body: some View {
        if let translatingItem {
            ClipboardTranslationView(item: translatingItem) {
                withAnimation(.snappy(duration: 0.2)) { self.translatingItem = nil }
            }
            .transition(.opacity)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                header

                if store.items.isEmpty {
                    FilesEmptyState(symbol: "doc.on.clipboard", text: "Kopyaladıkların burada görünür")
                } else {
                    ScrollView {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 180), spacing: 8)],
                            spacing: 8
                        ) {
                            ForEach(store.items) { item in
                                card(for: item)
                            }
                        }
                    }
                    .scrollIndicators(.never)
                }
            }
            .transition(.opacity)
        }
    }

    // MARK: - Başlık

    private var header: some View {
        HStack(spacing: 6) {
            Text("Pano")
                .font(.system(size: 12, weight: .semibold))
            Text("\(store.items.count) / \(ClipboardStore.maxItems)")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))

            Spacer()

            if !store.items.isEmpty {
                // İki adımlı: ilk tık onay ister, 3 sn içinde ikinci tık temizler.
                Button {
                    if isConfirmingClear {
                        store.clear()
                        isConfirmingClear = false
                    } else {
                        isConfirmingClear = true
                        Task {
                            try? await Task.sleep(for: .seconds(3))
                            isConfirmingClear = false
                        }
                    }
                } label: {
                    Label(isConfirmingClear ? "Emin misin?" : "Geçmişi temizle", systemImage: "trash")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isConfirmingClear ? .red : .white.opacity(0.6))
                        .padding(.horizontal, 8)
                        .frame(height: 20)
                        .background(Capsule().fill(.white.opacity(isConfirmingClear ? 0.12 : 0.06)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(.white.opacity(0.85))
        .frame(height: 22)
    }

    // MARK: - Kart

    @ViewBuilder
    private func card(for item: ClipboardItem) -> some View {
        let exportURL = store.exportURL(for: item)
        let rowView = ClipboardCard(item: item, exportURL: exportURL, isJustCopied: justCopiedID == item.id)
            .onTapGesture { copy(item) }
            .contextMenu {
                Button("Kopyala") { copy(item) }
                // Ayrı pencerede açılır. Görseller düzenlenmez; görselli metinde sadece yazı düzenlenir.
                if item.kind != .image {
                    Button("Düzenle…") {
                        ClipboardEditorWindows.shared.open(item)
                    }
                }
                // Metinler doğrudan, görseller içindeki yazı çıkarılarak çevrilir.
                Button("Çevir") {
                    withAnimation(.snappy(duration: 0.2)) { translatingItem = item }
                }
                // Metin kartı: metin soru kutusuna; görsel kartı: görsel ek olarak.
                if item.kind == .image {
                    AskAIMenu(files: exportURL.map { [$0] } ?? [])
                } else {
                    AskAIMenu(text: store.fullText(for: item))
                }
                if let exportURL {
                    Button("Finder'da Göster") {
                        NSWorkspace.shared.activateFileViewerSelecting([exportURL])
                    }
                }
                Divider()
                Button("Sil", role: .destructive) { store.delete(item) }
            }

        // Sadece dosyası olanlar sürüklenir (gerçek dosya URL'si).
        if let exportURL {
            rowView.onDrag { NSItemProvider(object: exportURL as NSURL) }
        } else {
            rowView
        }
    }

    private func copy(_ item: ClipboardItem) {
        store.copyToPasteboard(item)
        withAnimation(.easeOut(duration: 0.15)) { justCopiedID = item.id }
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            if justCopiedID == item.id {
                withAnimation(.easeOut(duration: 0.2)) { justCopiedID = nil }
            }
        }
    }
}
