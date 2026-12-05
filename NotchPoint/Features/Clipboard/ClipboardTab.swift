//
//  ClipboardTab.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Pano geçmişi, kart ızgarası. Tıkla: tekrar panoya kopyala. Sürükle: dosyası olanlar
/// (uzun metin, görselli metin, görsel) başka uygulamalara bırakılabilir.
/// Sağ tık: Kopyala / Çevir / Finder'da Göster / Sil. "Çevir" paneli ikiye böler.
///
/// Klavye: ←→↑↓ kart seç · ⏎ seçiliyi kopyala · en üst satırda ↑ (veya seçim yokken Esc)
/// sekme çubuğuna çıkar (`NotchKeyboard`).
struct ClipboardTab: View {
    private let store = ClipboardStore.shared

    @State private var justCopiedID: UUID?
    @State private var isConfirmingClear = false
    /// Çeviri ekranında açık olan kart; `nil` ise kart ızgarası.
    @State private var translatingItem: ClipboardItem?

    /// Klavyeyle seçili kart.
    @State private var selectedID: UUID?
    @FocusState private var isGridFocused: Bool
    /// Uyarlanabilir ızgaradaki sütun sayısı (↑ ↓ bu kadar kart atlar); genişlikten hesaplanır.
    @State private var columnCount = 1
    private static let minCardWidth: CGFloat = 180
    private static let gridSpacing: CGFloat = 8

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
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: Self.minCardWidth), spacing: Self.gridSpacing)],
                                spacing: Self.gridSpacing
                            ) {
                                ForEach(store.items) { item in
                                    card(for: item)
                                        .id(item.id)
                                }
                            }
                        }
                        .scrollIndicators(.never)
                        // Uyarlanabilir ızgara: sığan sütun = (genişlik + aralık) / (en az kart + aralık).
                        .onGeometryChange(for: Int.self) { geometry in
                            max(1, Int((geometry.size.width + Self.gridSpacing) / (Self.minCardWidth + Self.gridSpacing)))
                        } action: { columnCount = $0 }
                        .onChange(of: selectedID) { _, id in
                            guard let id else { return }
                            withAnimation(.snappy(duration: 0.2)) { proxy.scrollTo(id) }
                        }
                    }
                }
            }
            .focusable()
            .focused($isGridFocused)
            .focusEffectDisabled()
            .onKeyPress(phases: .down, action: handleKey)
            // Sekme çubuğundan ↓ / ⏎ ile inilince ızgara odak alır, seçili yoksa ilk kart seçilir.
            .onChange(of: NotchKeyboard.shared.contentFocusRequest) {
                isGridFocused = true
                if selectedID == nil { selectedID = store.items.first?.id }
            }
            .transition(.opacity)
        }
    }

    // MARK: - Klavye

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        let ids = store.items.map(\.id)
        let index = selectedID.flatMap { ids.firstIndex(of: $0) }

        switch press.key {
        case .leftArrow: move(to: (index ?? 0) - 1, in: ids)
        case .rightArrow: move(to: index.map { $0 + 1 } ?? 0, in: ids)
        case .downArrow: move(to: index.map { $0 + columnCount } ?? 0, in: ids)
        case .upArrow:
            // Seçim yok ya da ilk satırda: sekme çubuğuna çık.
            guard let index, index >= columnCount else {
                NotchKeyboard.shared.focusTabBar()
                return .handled
            }
            move(to: index - columnCount, in: ids)
        case .return:
            guard let item = store.items.first(where: { $0.id == selectedID }) else { return .ignored }
            copy(item)
        case .escape:
            if selectedID != nil {
                selectedID = nil
            } else {
                // Temizlenecek bir şey yok: bir kat yukarı, sekme çubuğuna.
                NotchKeyboard.shared.focusTabBar()
            }
        default:
            return .ignored
        }
        return .handled
    }

    /// Kenarlarda durur (başa/sona sarmaz).
    private func move(to index: Int, in ids: [UUID]) {
        guard !ids.isEmpty else { return }
        selectedID = ids[min(max(index, 0), ids.count - 1)]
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
            // Klavyeyle seçili kart (sekme çubuğundaki çerçeveyle aynı görünüm).
            .overlay {
                if selectedID == item.id {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.7), lineWidth: 1.5)
                }
            }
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
