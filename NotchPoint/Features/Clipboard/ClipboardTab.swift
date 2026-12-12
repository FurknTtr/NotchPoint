//
//  ClipboardTab.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Pano geçmişi, kart ızgarası. Tıkla: tekrar panoya kopyala. Sürükle: dosya olarak bırakılır
/// (görsel, uzun/görselli metin kendi dosyasıyla; kısa metin o anda yazılan .txt ile).
/// Sağ tık: Kopyala / Çevir / Finder'da Göster / Sil. "Çevir" paneli ikiye böler.
/// "AI'a toplu sor": kartlar tıklanarak seçilir, hepsi AI'a ek olarak hazırlanır.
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
    /// "AI'a toplu sor" seçim modu ve seçilen kartlar (seçim sırasıyla).
    @State private var isBatchSelecting = false
    @State private var batchIDs: [UUID] = []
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
                    FilesEmptyState(symbol: "doc.on.clipboard", text: loc("Kopyaladıkların burada görünür"))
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
            activate(item)
        case .escape:
            if isBatchSelecting {
                endBatchSelection()
            } else if selectedID != nil {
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
            Text(isBatchSelecting ? loc("AI'a sorulacakları seç") : loc("Pano"))
                .font(.system(size: 12, weight: .semibold))
            Text(isBatchSelecting ? "\(batchItems.count) / \(batchLimit)" : "\(store.items.count) / \(ClipboardStore.maxItems)")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))

            Spacer()

            if isBatchSelecting {
                headerButton(loc("Vazgeç"), systemImage: "xmark", action: endBatchSelection)
                headerButton(loc("\(AIChat.shared.provider.titleDative) sor"), systemImage: "sparkles", isProminent: true) {
                    let items = batchItems
                    endBatchSelection()
                    askAI(about: items)
                }
                .disabled(batchItems.isEmpty)
                .opacity(batchItems.isEmpty ? 0.4 : 1)
            } else if !store.items.isEmpty {
                headerButton(loc("AI'a toplu sor"), systemImage: "sparkles") {
                    isConfirmingClear = false
                    withAnimation(.snappy(duration: 0.2)) { isBatchSelecting = true }
                }
                .disabled(AIChat.shared.provider.executable == nil || batchLimit == 0)

                // İki adımlı: ilk tık onay ister, 3 sn içinde ikinci tık temizler.
                headerButton(
                    isConfirmingClear ? loc("Emin misin?") : loc("Geçmişi temizle"),
                    systemImage: "trash",
                    color: isConfirmingClear ? .red : nil,
                    isProminent: isConfirmingClear
                ) {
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
                }
            }
        }
        .foregroundStyle(.white.opacity(0.85))
        .frame(height: 22)
    }

    private func headerButton(
        _ title: String,
        systemImage: String,
        color: Color? = nil,
        isProminent: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(color ?? .white.opacity(isProminent ? 0.9 : 0.6))
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(Capsule().fill(.white.opacity(isProminent ? 0.12 : 0.06)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - AI'a toplu sor

    /// Seçim sürerken silinen kartlar kendiliğinden düşer.
    private var batchItems: [ClipboardItem] {
        batchIDs.compactMap { id in store.items.first { $0.id == id } }
    }

    /// AI tek soruda en fazla 5 dosya alır. AI cevap verirken kutuda bekleyen ekler silinmez,
    /// onların yeri düşülür (yoksa fazlası sessizce alınmazdı).
    private var batchLimit: Int {
        let chat = AIChat.shared
        return max(0, AIChat.maxAttachments - (chat.isRunning ? chat.pendingAttachments.count : 0))
    }

    private func toggleBatch(_ item: ClipboardItem) {
        if let index = batchIDs.firstIndex(of: item.id) {
            batchIDs.remove(at: index)
        } else if batchItems.count < batchLimit {
            batchIDs.append(item.id)
        }
    }

    private func endBatchSelection() {
        withAnimation(.snappy(duration: 0.2)) {
            isBatchSelecting = false
            batchIDs = []
        }
    }

    /// Görseller kendi dosyasıyla, metinler .txt olarak eklenir; soruyu kullanıcı yazar.
    private func askAI(about items: [ClipboardItem]) {
        AskAIMenu.ask(files: items.compactMap { item in
            item.kind == .image ? store.exportURL(for: item) : store.textFileURL(for: item)
        })
    }

    // MARK: - Kart

    @ViewBuilder
    private func card(for item: ClipboardItem) -> some View {
        let exportURL = store.exportURL(for: item)
        let batchNumber = batchItems.firstIndex { $0.id == item.id }.map { $0 + 1 }
        // Sağ tıktaki "AI'a sor" ile aynı: görsel ek olarak, metin soru kutusuna.
        let askAboutCard: () -> Void = {
            if item.kind == .image {
                AskAIMenu.ask(files: exportURL.map { [$0] } ?? [])
            } else {
                AskAIMenu.ask(text: store.fullText(for: item))
            }
        }
        ClipboardCard(
            item: item,
            exportURL: exportURL,
            isJustCopied: justCopiedID == item.id,
            onAskAI: isBatchSelecting ? nil : askAboutCard
        )
            .overlay(alignment: .topTrailing) {
                if isBatchSelecting { batchMark(number: batchNumber) }
            }
            // Sınır dolunca seçilemeyen kartlar soluk.
            .opacity(isBatchSelecting && batchNumber == nil && batchItems.count >= batchLimit ? 0.4 : 1)
            // Klavyeyle seçili kart (sekme çubuğundaki çerçeveyle aynı görünüm).
            .overlay {
                if selectedID == item.id {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.7), lineWidth: 1.5)
                }
            }
            .onTapGesture { activate(item) }
            .contextMenu {
                Button(loc("Kopyala")) { copy(item) }
                // Ayrı pencerede açılır. Görseller düzenlenmez; görselli metinde sadece yazı düzenlenir.
                if item.kind != .image {
                    Button(loc("Düzenle…")) {
                        ClipboardEditorWindows.shared.open(item)
                    }
                }
                // Metinler doğrudan, görseller içindeki yazı çıkarılarak çevrilir.
                Button(loc("Çevir")) {
                    withAnimation(.snappy(duration: 0.2)) { translatingItem = item }
                }
                // Metin kartı: metin soru kutusuna; görsel kartı: görsel ek olarak.
                if item.kind == .image {
                    AskAIMenu(files: exportURL.map { [$0] } ?? [])
                } else {
                    AskAIMenu(text: store.fullText(for: item))
                }
                if let exportURL {
                    Button(loc("Finder'da Göster")) {
                        NSWorkspace.shared.activateFileViewerSelecting([exportURL])
                    }
                }
                Divider()
                Button(loc("Sil"), role: .destructive) { store.delete(item) }
            }
            // Gerçek dosya URL'si sürüklenir. Dosyası olmayan kısa metnin .txt'si sürükleme başlarken yazılır.
            .onDrag {
                guard let url = exportURL ?? store.textFileURL(for: item) else { return NSItemProvider() }
                return NSItemProvider(object: url as NSURL)
            }
    }

    /// Seçim modunda kartın köşesi: boş daire ya da seçim sırası.
    private func batchMark(number: Int?) -> some View {
        ZStack {
            Circle().fill(number == nil ? .black.opacity(0.5) : Color.accentColor)
            Circle().strokeBorder(.white.opacity(0.8), lineWidth: 1)
            if let number {
                Text("\(number)")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 18, height: 18)
        .padding(6)
        .allowsHitTesting(false)
    }

    /// Karta tıklama / ⏎: normalde kopyalar, seçim modunda seçer.
    private func activate(_ item: ClipboardItem) {
        if isBatchSelecting {
            toggleBatch(item)
        } else {
            copy(item)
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
