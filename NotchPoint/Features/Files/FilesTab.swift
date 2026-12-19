//
//  FilesTab.swift
//  NotchPoint
//

import AppKit
import QuickLook
import SwiftUI

/// Dosyalar sekmesi: solda baloncuklar, sağında bir veya iki sayfa, altta son indirilenler.
/// Dosyalar sürüklenip başka uygulamalara bırakılabilir.
///
/// Klavye: ←→↑↓ seç · ⏎ / ⌘↓ aç · ⌫ / ⌘↑ üst klasör · boşluk Quick Look · Esc temizle ·
/// harf yazmaya başlamak aramayı açar. En üst satırda ↑ (veya temizlenecek bir şey yokken Esc)
/// sekme çubuğuna çıkar (`NotchKeyboard`).
struct FilesTab: View {
    @Environment(FilesBrowser.self) private var browser
    private let settings = AppSettings.shared

    @State private var searchText = ""
    @State private var searchScope: FileSearchScope = .currentFolder
    @State private var selection: URL?
    /// Seçimin hangi sayfada yapıldığı (aynı dosya iki yarıda da olabilir). Arama ve "Son" şeridinde `nil`.
    @State private var selectedPane: FilesSource?
    @State private var previewURL: URL?
    /// Sayfaların sütun sayıları: ↑↓ bir satır atlasın.
    @State private var columns: [FilesSource: Int] = [:]
    @State private var bubbleDrag = BubbleDrag()
    @FocusState private var focus: FilesFocus?

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Klavyeyle gezinilen liste: arama sonuçları ya da etkin sayfanın içeriği.
    private var activeItems: [FileItem] {
        isSearching ? browser.search.results : browser.items(in: browser.activeSource)
    }

    private func actions(in source: FilesSource?) -> FileActions {
        var actions = FileActions(
            select: { item in
                select(item, in: source)
                if focus != .search { focus = .browser }
            },
            activate: { activate($0, from: source) },
            preview: { previewURL = $0.url }
        )
        // Desk içindeki öğeler için: sağ tıkta "Desk'ten Kaldır" da var.
        if let deskID = source?.deskID {
            actions.removeFromDesk = { browser.desks.remove($0.url, from: deskID) }
        }
        return actions
    }

    private func select(_ item: FileItem, in source: FilesSource?) {
        selection = item.url
        selectedPane = source
        if let source { browser.activate(source) }
    }

    private func clearSelection() {
        selection = nil
        selectedPane = nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FilesHeader(
                searchText: $searchText,
                searchScope: $searchScope,
                focus: $focus,
                isSearching: isSearching,
                drag: bubbleDrag,
                onSubmitSearch: activateSelectionOrFirst
            )

            HStack(spacing: 10) {
                FilesBubbleColumn(drag: bubbleDrag)

                FilesPaneArea(
                    isSearching: isSearching,
                    selection: { $0 == selectedPane ? selection : nil },
                    actions: actions,
                    columns: $columns
                )
                .overlay { PaneDropHint(drag: bubbleDrag) }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(BubbleDrag.space)) } action: {
                    bubbleDrag.area = $0
                }
            }
            .frame(maxHeight: .infinity)

            if !isSearching, !browser.recents.items.isEmpty {
                RecentDownloadsStrip(
                    items: browser.recents.items,
                    selection: selectedPane == nil ? selection : nil,
                    actions: actions(in: nil)
                )
            }
        }
        .overlay { BubbleDragGhost(drag: bubbleDrag) }
        .coordinateSpace(.named(BubbleDrag.space))
        .focusable()
        .focused($focus, equals: .browser)
        .focusEffectDisabled()
        .onKeyPress(phases: .down, action: handleKey)
        .quickLookPreview($previewURL, in: quickLookURLs)
        .onChange(of: settings.filesFolderURL, initial: true) { _, url in
            browser.setRoot(url)
        }
        .onChange(of: searchText) {
            runSearch()
        }
        .onChange(of: searchScope) {
            runSearch()
        }
        .onChange(of: browser.folder.currentURL) { if selectedPane == .folder { clearSelection() } }
        .onChange(of: browser.downloads.currentURL) { if selectedPane == .downloads { clearSelection() } }
        .onChange(of: browser.shownFolder?.currentURL) {
            // "Bu klasör" ararken konum değişirse yeni klasörde ara.
            if isSearching, searchScope == .currentFolder { runSearch() }
        }
        // "Son" şeridi sadece sekme görünürken güncellenir; kapalıyken biriken tek seferde işlenir.
        // Sekme geçiş/panel açılış animasyonu bitsin diye kısa bir bekleme: bu işler ana iş
        // parçacığında anlık yük oluşturup animasyonu (sekme vurgusunu) takıltıyordu.
        .task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            browser.recents.setVisible(true)
            browser.locations.refresh()
        }
        .onDisappear { browser.recents.setVisible(false) }
        // Sekme çubuğundan ↓ / ⏎ ile inilince ızgara odak alır, seçili yoksa ilk öğe seçilir.
        .onChange(of: NotchKeyboard.shared.contentFocusRequest) {
            focus = .browser
            if selection == nil { moveSelection(by: 0) }
        }
        // Sayfalar değişince arama kapsamı da değişir.
        .onChange(of: browser.panes) {
            if isSearching { runSearch() } else { clearSelection() }
        }
    }

    private func runSearch() {
        clearSelection()
        let folder = searchScope == .everywhere ? nil : browser.shownFolder?.currentURL
        browser.search.search(searchText, in: folder)
    }

    /// Seçilebilen bütün dosyalar (aranırken yanda açık duran desk'inkiler de).
    private var selectableItems: [FileItem] {
        let deskItems = isSearching ? browser.panes.sources.filter { $0.deskID != nil }.flatMap(browser.items(in:)) : []
        return activeItems + deskItems + browser.recents.items
    }

    private var quickLookURLs: [URL] {
        selectableItems.map(\.url)
    }

    // MARK: - Klavye

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        let command = press.modifiers.contains(.command)

        switch press.key {
        case .upArrow where command, .delete:
            guard focus != .search else { return .ignored }
            goBack()
        case .downArrow where command, .return:
            activateSelectionOrFirst()
        case .leftArrow:
            guard focus != .search else { return .ignored }
            moveSideways(by: -1)
        case .rightArrow:
            guard focus != .search else { return .ignored }
            moveSideways(by: 1)
        case .upArrow:
            let step = rowStep
            // Arama kutusunda veya en üst satırda: sekme çubuğuna çık.
            if focus == .search || isAtTopRow(step: step) {
                NotchKeyboard.shared.focusTabBar()
            } else {
                moveSelection(by: -step)
            }
        case .downArrow:
            moveSelection(by: rowStep)
            // Arama kutusundan aşağı ok: sonuçlara geç.
            if focus == .search { focus = .browser }
        case .space:
            guard focus != .search else { return .ignored }
            togglePreview()
        case .escape:
            if isSearching {
                searchText = ""
            } else if selection != nil {
                clearSelection()
            } else {
                // Temizlenecek bir şey yok: bir kat yukarı, sekme çubuğuna.
                NotchKeyboard.shared.focusTabBar()
            }
            focus = .browser
        default:
            return startSearchIfTyping(press)
        }
        return .handled
    }

    /// Izgaradayken harf/rakam yazılırsa aramaya yönlendir.
    private func startSearchIfTyping(_ press: KeyPress) -> KeyPress.Result {
        guard focus != .search,
              press.modifiers.subtracting(.shift).isEmpty,
              let character = press.characters.first,
              character.isLetter || character.isNumber
        else { return .ignored }

        searchText += press.characters
        focus = .search
        return .handled
    }

    /// Seçim yok ya da ilk satırda: yukarıda başka öğe kalmadı.
    private func isAtTopRow(step: Int) -> Bool {
        guard let current = activeItems.firstIndex(where: { $0.url == selection }) else { return true }
        return current < step
    }

    /// ↑↓ ile atlanan öğe sayısı.
    private var rowStep: Int {
        isSearching ? 1 : columns[browser.activeSource] ?? 1
    }

    private func moveSelection(by delta: Int) {
        let source = isSearching ? nil : browser.activeSource
        let items = activeItems
        guard let current = items.firstIndex(where: { $0.url == selection }), selectedPane == source else {
            if let first = items.first { select(first, in: source) }
            return
        }

        select(items[min(max(current + delta, 0), items.count - 1)], in: source)
    }

    /// ← →: iki sayfa açıkken sonuncudan sağdakine, ilkten soldakine geçer.
    private func moveSideways(by delta: Int) {
        let sources = browser.panes.sources
        if !isSearching, sources.count == 2, browser.activeSource == (delta > 0 ? sources[0] : sources[1]) {
            let items = activeItems
            let other = delta > 0 ? sources[1] : sources[0]
            let isAtEdge = items.isEmpty || selection == (delta > 0 ? items.last : items.first)?.url
            if isAtEdge, let target = delta > 0 ? browser.items(in: other).first : browser.items(in: other).last {
                select(target, in: other)
                return
            }
        }
        moveSelection(by: delta)
    }

    // MARK: - Eylemler

    /// Çift tık / ⏎: klasöre gir, dosyayı varsayılan uygulamayla aç.
    private func activate(_ item: FileItem, from source: FilesSource?) {
        if item.isDirectory {
            searchText = ""
            browser.enter(item.url, from: source)
            focus = .browser
        } else {
            NSWorkspace.shared.open(item.url)
        }
    }

    private func activateSelectionOrFirst() {
        let source = isSearching ? nil : browser.activeSource
        if let selected = selectableItems.first(where: { $0.url == selection }) {
            activate(selected, from: source)
        } else if let first = activeItems.first {
            activate(first, from: source)
        }
    }

    private func goBack() {
        if isSearching {
            searchText = ""
        } else {
            browser.shownFolder?.goBack()
        }
    }

    private func togglePreview() {
        previewURL = previewURL == nil ? selection : nil
    }
}
