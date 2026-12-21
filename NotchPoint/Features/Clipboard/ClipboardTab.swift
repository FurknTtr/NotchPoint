//
//  ClipboardTab.swift
//  NotchPoint
//

import AppKit
import QuickLook
import SwiftUI

/// Pano geçmişi, kart ızgarası. Tıkla: tekrar panoya kopyala. Sürükle: dosya olarak bırakılır
/// (görsel, uzun/görselli metin kendi dosyasıyla; kısa metin o anda yazılan .txt ile).
/// Sağ tık: Kopyala / İğnele / Çevir / Finder'da Göster / Sil. "Çevir" paneli ikiye böler.
/// Başlıktaki baloncuklar görselleri, metinleri, bağlantıları ya da iğnelileri süzer (`ClipboardFilter`). İğneliler
/// süzülüyken kartlar birbirinin üstüne sürüklenip sıralanır.
/// "Seç" (veya ⌘-tık): kartlar seçilir; seçilenlerden birini sürükleyince hepsi birlikte gider, "Sil" seçilenleri siler.
///
/// Boşluk: farenin altındaki (ya da oklarla seçilen) kartı önizler; ← → ile diğerlerine geçilir.
///
/// Klavye: ←→↑↓ kart seç · ⏎ seçiliyi kopyala · en üst satırda ↑ (veya seçim yokken Esc)
/// sekme çubuğuna çıkar (`NotchKeyboard`).
struct ClipboardTab: View {
    private let store = ClipboardStore.shared

    @State private var justCopiedID: UUID?
    /// "Sil"e bir kez basıldı, düğme ne silineceğini soruyor.
    @State private var isConfirmingDelete = false
    @State private var confirmTimeout: Task<Void, Never>?
    /// Çeviri ekranında açık olan kart; `nil` ise kart ızgarası.
    @State private var translatingItem: ClipboardItem?

    /// Klavyeyle seçili kart.
    @State private var selectedID: UUID?
    @FocusState private var isGridFocused: Bool
    /// Uyarlanabilir ızgaradaki sütun sayısı (↑ ↓ bu kadar kart atlar); genişlikten hesaplanır.
    @State private var columnCount = 1
    /// Seçim modu ve seçilen kartlar (seçim sırasıyla).
    @State private var isBatchSelecting = false
    @State private var batchIDs: [UUID] = []
    @State private var filter = ClipboardFilter()
    /// İsmi yazılan kart ve Esc ile dönülecek eski ismi.
    @State private var naming: (id: UUID, oldName: String)?
    /// Başlıkta kısa süre görünen uyarı (iğneler dolu).
    @State private var notice: String?
    private static let minCardWidth: CGFloat = 180
    static let gridSpacing: CGFloat = 8
    @State private var locator = ClipboardGridLocator()
    @State private var preview = QuickPreview()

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
                } else if visibleItems.isEmpty {
                    FilesEmptyState(symbol: "line.3.horizontal.decrease.circle", text: loc("Bu filtrede kart yok"))
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: Self.minCardWidth), spacing: Self.gridSpacing)],
                                spacing: Self.gridSpacing
                            ) {
                                ForEach(visibleItems) { item in
                                    card(for: item)
                                        .id(item.id)
                                }
                            }
                            // Sürüklenen kart seçiliyse bütün seçilenler birlikte gider, değilse sadece kendisi.
                            .clipboardDragContainer(selection: isBatchSelecting ? batchIDs : [], file: dragFile)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { locator.gridFrame = $0 }
                        }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { locator.viewport = $0 }
                        .scrollIndicators(.never)
                        .onGeometryChange(for: Int.self) { geometry in
                            Self.columnCount(width: geometry.size.width)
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
            .quickLookPreview($preview.url, in: preview.urls)
            .onDisappear { preview.close() }
            // Sekme çubuğundan ↓ / ⏎ ile inilince ızgara odak alır, seçili yoksa ilk kart seçilir.
            .onChange(of: NotchKeyboard.shared.contentFocusRequest) {
                isGridFocused = true
                if selectedID == nil { selectedID = visibleItems.first?.id }
            }
            .transition(.opacity)
        }
    }

    /// Uyarlanabilir ızgara: sığan sütun = (genişlik + aralık) / (en az kart + aralık).
    static func columnCount(width: CGFloat) -> Int {
        max(1, Int((width + gridSpacing) / (minCardWidth + gridSpacing)))
    }

    private var visibleItems: [ClipboardItem] { filter.apply(to: store.items) }

    // MARK: - Klavye

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        // İsim yazılırken tuşlar kutudan önce buraya geliyor; kutuya bırakılır, Esc vazgeçirir.
        if let naming {
            guard press.key == .escape else { return .ignored }
            store.setName(naming.oldName, of: naming.id)
            self.naming = nil
            return .handled
        }
        if preview.isOpen {
            switch press.key {
            case .space, .escape: preview.close()
            case .leftArrow, .upArrow: preview.step(by: -1)
            case .rightArrow, .downArrow: preview.step(by: 1)
            default: return .ignored
            }
            return .handled
        }
        let ids = visibleItems.map(\.id)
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
        case .space:
            previewCurrent()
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
        locator.didMoveByKeyboard()
        selectedID = ids[min(max(index, 0), ids.count - 1)]
    }

    // MARK: - Önizleme

    /// Seçim modunda seçilenler; değilse en son ne kullanıldıysa: fare oynadıysa altındaki kart, oklarla gezildiyse
    /// seçili kart.
    private func previewCurrent() {
        let items = visibleItems
        let hovered = locator.indexUnderMouse(count: items.count).map { items[$0] }
        if !batchItems.isEmpty {
            showPreview(batchItems.first { $0.id == hovered?.id } ?? batchItems[0])
            return
        }
        let selected = items.first { $0.id == selectedID }
        let usesKeyboard = selected != nil && !locator.hasMouseMovedSinceKeyboard
        if let item = usesKeyboard ? selected : hovered ?? selected { showPreview(item) }
    }

    /// ← → ile seçilenler arasında, kart seçili değilse görünen bütün kartlar arasında gezilir.
    private func showPreview(_ item: ClipboardItem) {
        let group = batchItems.contains { $0.id == item.id } ? batchItems : visibleItems
        preview.open(fileURL(for: item), in: group.compactMap(fileURL))
    }

    // MARK: - Başlık

    private var header: some View {
        HStack(spacing: 6) {
            Text(isBatchSelecting ? loc("Birlikte sürükle") : loc("Pano"))
                .font(.system(size: 12, weight: .semibold))
            Text(countText)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
            if !store.items.isEmpty { ClipboardFilterBar(filter: $filter) }
            if let notice {
                Text(notice)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .transition(.opacity)
            }

            Spacer()

            if isBatchSelecting {
                // Seçimden fareyle çıkmanın tek yolu.
                headerButton(loc("Vazgeç"), systemImage: "xmark", isProminent: true, action: endBatchSelection)
            } else if !store.items.isEmpty {
                headerButton(loc("Seç"), systemImage: "checkmark.circle") {
                    withAnimation(.snappy(duration: 0.2)) { isBatchSelecting = true }
                }
                .help(loc("Seçip birlikte sürükle ya da sil (⌘-tık da seçer)"))
            }
            if !batchItems.isEmpty || !bulkDeletable.isEmpty { deleteButton }
        }
        // Soru hangi kartlar için sorulduysa onun için geçerli.
        .onChange(of: batchIDs) { cancelDelete() }
        .onChange(of: isBatchSelecting) { cancelDelete() }
        .onChange(of: filter) {
            cancelDelete()
            // Görünmeyen kart seçili kalıp farkında olmadan silinmesin ya da sürüklenmesin.
            let visible = Set(visibleItems.map(\.id))
            batchIDs.removeAll { !visible.contains($0) }
            if let selectedID, !visible.contains(selectedID) { self.selectedID = nil }
        }
        .foregroundStyle(.white.opacity(0.85))
        .frame(height: 22)
    }

    private var countText: String {
        if isBatchSelecting { return loc("\(batchItems.count) seçili") }
        if filter.isActive { return "\(visibleItems.count)" }
        return "\(store.unpinnedItems.count) / \(ClipboardStore.maxItems)"
    }

    /// Seçim yokken Sil'in sileceği kartlar: görünenler. İğneliler sadece seçerek ya da sağ tıkla silinir.
    private var bulkDeletable: [ClipboardItem] { visibleItems.filter { !$0.isPinned } }

    private var deleteQuestion: String {
        if !batchItems.isEmpty { return loc("\(batchItems.count) kartı sil?") }
        switch filter.kind {
        case .image: return loc("\(bulkDeletable.count) görseli sil?")
        case .text: return loc("\(bulkDeletable.count) metni sil?")
        case .link: return loc("\(bulkDeletable.count) bağlantıyı sil?")
        case nil: return loc("Tümünü sil?")
        }
    }

    /// İki adımlı: ilk tık ne silineceğini sorar, 3 sn içinde ikinci tık siler. Seçili kart varsa onları, yoksa görünenleri.
    private var deleteButton: some View {
        let targets = batchItems.isEmpty ? bulkDeletable : batchItems
        return headerButton(
            isConfirmingDelete ? deleteQuestion : loc("Sil"),
            systemImage: "trash",
            color: isConfirmingDelete ? .red : nil,
            isProminent: isConfirmingDelete
        ) {
            guard isConfirmingDelete else {
                isConfirmingDelete = true
                confirmTimeout = Task {
                    try? await Task.sleep(for: .seconds(3))
                    if !Task.isCancelled { isConfirmingDelete = false }
                }
                return
            }
            cancelDelete()
            store.delete(targets)
            endBatchSelection()
        }
    }

    private func cancelDelete() {
        confirmTimeout?.cancel()
        isConfirmingDelete = false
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

    // MARK: - Seçim: birlikte sürükle ya da sil

    /// Seçim sürerken silinen kartlar kendiliğinden düşer.
    private var batchItems: [ClipboardItem] {
        batchIDs.compactMap { id in store.items.first { $0.id == id } }
    }

    private func toggleBatch(_ item: ClipboardItem) {
        if let index = batchIDs.firstIndex(of: item.id) {
            batchIDs.remove(at: index)
        } else {
            batchIDs.append(item.id)
        }
    }

    /// Kartın sürüklenen ve önizlenen dosyası: görsel ve uzun metin kendi dosyası, kısa metin o anda yazılan .txt.
    private func fileURL(for item: ClipboardItem) -> URL? {
        store.exportURL(for: item) ?? store.textFileURL(for: item)
    }

    private func dragFile(for id: UUID) -> ClipboardDragFile? {
        guard let item = store.items.first(where: { $0.id == id }), let url = fileURL(for: item) else { return nil }
        return ClipboardDragFile(id: id, url: url)
    }

    private func endBatchSelection() {
        withAnimation(.snappy(duration: 0.2)) {
            isBatchSelecting = false
            batchIDs = []
        }
    }

    // MARK: - Kart

    @ViewBuilder
    private func card(for item: ClipboardItem) -> some View {
        let exportURL = store.exportURL(for: item)
        let batchNumber = batchItems.firstIndex { $0.id == item.id }.map { $0 + 1 }
        ClipboardCard(
            item: item,
            exportURL: exportURL,
            isJustCopied: justCopiedID == item.id,
            isSelecting: isBatchSelecting,
            isNaming: naming?.id == item.id,
            onName: { startNaming(item) },
            onNamed: { finishNaming(item.id) },
            onPin: { togglePin(item) },
            onPreview: { showPreview(item) }
        )
            .overlay(alignment: .topTrailing) {
                if isBatchSelecting { batchMark(number: batchNumber) }
            }
            // Klavyeyle seçili kart (sekme çubuğundaki çerçeveyle aynı görünüm).
            .overlay {
                if selectedID == item.id {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.7), lineWidth: 1.5)
                }
            }
            .onTapGesture { activate(item) }
            .contextMenu {
                Button(loc("Kopyala")) { copy(item) }
                Button("Quick Look") { showPreview(item) }
                Button(item.isPinned ? loc("İğneyi kaldır") : loc("İğnele")) { togglePin(item) }
                if item.isPinned {
                    Button(item.name == nil ? loc("İsim ver") : loc("İsmi değiştir")) { startNaming(item) }
                }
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
                if let exportURL {
                    Button(loc("Finder'da Göster")) {
                        NSWorkspace.shared.activateFileViewerSelecting([exportURL])
                    }
                }
                Divider()
                Button(loc("Sil"), role: .destructive) { store.delete([item]) }
            }
            // Sürüklenecek dosyayı ızgaradaki kap verir (seçiliyse diğer seçilenlerle birlikte).
            .clipboardDraggable(id: item.id, file: dragFile)
            .sortsPins(filter.pinnedOnly, onto: item.id)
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

    /// Karta tıklama / ⏎: normalde kopyalar, seçim modunda seçer. ⌘-tık seçim modunu açıp seçer.
    private func activate(_ item: ClipboardItem) {
        if !isBatchSelecting, NSEvent.modifierFlags.contains(.command) {
            withAnimation(.snappy(duration: 0.2)) { isBatchSelecting = true }
        }
        if isBatchSelecting {
            toggleBatch(item)
        } else {
            copy(item)
        }
    }

    // MARK: - İğne ve isim

    private func togglePin(_ item: ClipboardItem) {
        if naming?.id == item.id { naming = nil }
        guard !store.togglePin(item) else { return }
        let text = loc("\(ClipboardStore.maxPins) iğne dolu, önce birini kaldır")
        withAnimation { notice = text }
        Task {
            try? await Task.sleep(for: .seconds(3))
            withAnimation { notice = nil }
        }
    }

    private func startNaming(_ item: ClipboardItem) {
        if naming?.id == item.id {
            finishNaming(item.id)
        } else {
            naming = (item.id, item.name ?? "")
        }
    }

    private func finishNaming(_ id: UUID) {
        guard naming?.id == id else { return }
        let name = store.items.first { $0.id == id }?.name ?? ""
        store.setName(name.trimmingCharacters(in: .whitespacesAndNewlines), of: id)
        naming = nil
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
