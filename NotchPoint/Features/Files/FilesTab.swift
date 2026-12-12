//
//  FilesTab.swift
//  NotchPoint
//

import AppKit
import QuickLook
import SwiftUI

/// Dosyalar sekmesi: arama, klasör ızgarası ve son indirilenler.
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
    @State private var previewURL: URL?
    @State private var gridColumns = 1
    @FocusState private var focus: FilesFocus?

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var desks: DeskStore { browser.desks }

    /// "Sadece desk" veya "iki desk" modu: klasör gizli, arama her yerde arar
    /// ve sonuçlar desk'e eklenebilir.
    private var isDeskOnly: Bool { desks.hidesFolder }

    /// Görünen desk'lerdeki tüm dosyalar.
    private var visibleDeskFiles: [FileItem] {
        desks.visibleDesks.flatMap { desks.files(in: $0.id) }
    }

    /// Klavyeyle gezinilen liste: arama sonuçları, açık desk(ler) ya da klasör içeriği.
    private var activeItems: [FileItem] {
        if isSearching { return browser.search.results }
        if isDeskOnly { return visibleDeskFiles }
        return browser.items
    }

    private var actions: FileActions {
        FileActions(
            select: { item in
                selection = item.url
                if focus != .search { focus = .browser }
            },
            activate: activate,
            preview: { previewURL = $0.url }
        )
    }

    /// Desk içindeki öğeler için: sağ tıkta "Desk'ten Kaldır" da var.
    private func deskActions(for deskID: UUID) -> FileActions {
        var actions = actions
        actions.removeFromDesk = { desks.remove($0.url, from: deskID) }
        return actions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FilesHeader(
                searchText: $searchText,
                searchScope: $searchScope,
                focus: $focus,
                isSearching: isSearching,
                onSubmitSearch: activateSelectionOrFirst
            )

            mainContent
                .frame(maxHeight: .infinity)

            if !isSearching, !browser.recents.items.isEmpty {
                RecentDownloadsStrip(items: browser.recents.items, selection: selection, actions: actions)
            }
        }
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
        .onChange(of: browser.currentURL) {
            // "Bu klasör" ararken konum değişirse yeni klasörde ara.
            if isSearching, searchScope == .currentFolder {
                runSearch()
            } else {
                selection = nil
            }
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
        .onChange(of: desks.activeDeskID) { modeChanged() }
        .onChange(of: desks.layout) { modeChanged() }
    }

    /// Desk açılıp kapanınca veya mod değişince arama kapsamı da değişir.
    private func modeChanged() {
        if isSearching {
            runSearch()
        } else {
            selection = nil
        }
    }

    private func runSearch() {
        selection = nil
        let folder = isDeskOnly || searchScope == .everywhere ? nil : browser.currentURL
        browser.search.search(searchText, in: folder)
    }

    private var quickLookURLs: [URL] {
        (activeItems + visibleDeskFiles + browser.recents.items).map(\.url)
    }

    // MARK: - İçerik

    @ViewBuilder
    private var mainContent: some View {
        if let deskID = desks.activeDeskID {
            switch desks.effectiveLayout {
            case .deskOnly:
                if isSearching {
                    searchResults(addingTo: desks.visibleDesks)
                } else {
                    DeskPane(
                        deskID: deskID,
                        selection: selection,
                        actions: deskActions(for: deskID),
                        emptyHint: loc("Desk boş — yukarıdan arayıp ekle")
                    )
                }
            case .sideBySide:
                // Solda klasör, sağda desk. Aktarım sadece klasörden desk'e.
                HStack(spacing: 8) {
                    folderContent
                        .frame(maxWidth: .infinity)
                    DeskPane(
                        deskID: deskID,
                        selection: selection,
                        actions: deskActions(for: deskID),
                        emptyHint: loc("Soldan dosya sürükle")
                    )
                    .frame(maxWidth: .infinity)
                }
            case .twoDesks:
                if isSearching {
                    searchResults(addingTo: desks.visibleDesks)
                } else {
                    // İki desk yan yana; aralarında sürükleyerek taşınır.
                    HStack(spacing: 8) {
                        ForEach(desks.visibleDesks) { desk in
                            DeskPane(
                                deskID: desk.id,
                                selection: selection,
                                actions: deskActions(for: desk.id),
                                emptyHint: loc("Diğer desk'ten sürükle"),
                                title: desk.name
                            )
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        } else {
            folderContent
        }
    }

    private func searchResults(addingTo targets: [Desk] = []) -> some View {
        FileSearchResults(
            results: browser.search.results,
            isSearching: browser.search.isSearching,
            selection: selection,
            actions: actions,
            deskTargets: targets,
            addToDesk: { item, deskID in desks.add([item.url], to: deskID) },
            isInDesk: { item, deskID in desks.contains(item.url, in: deskID) }
        )
    }

    @ViewBuilder
    private var folderContent: some View {
        if isSearching {
            searchResults()
        } else if let errorMessage = browser.errorMessage {
            FilesEmptyState(symbol: "exclamationmark.triangle", text: errorMessage)
        } else if browser.items.isEmpty {
            FilesEmptyState(symbol: "tray", text: loc("Klasör boş"))
        } else {
            FileGrid(items: browser.items, selection: selection, columnCount: $gridColumns, actions: actions)
        }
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
            moveSelection(by: -1)
        case .rightArrow:
            guard focus != .search else { return .ignored }
            moveSelection(by: 1)
        case .upArrow:
            let step = isSearching ? 1 : gridColumns
            // Arama kutusunda veya en üst satırda: sekme çubuğuna çık.
            if focus == .search || isAtTopRow(step: step) {
                NotchKeyboard.shared.focusTabBar()
            } else {
                moveSelection(by: -step)
            }
        case .downArrow:
            moveSelection(by: isSearching ? 1 : gridColumns)
            // Arama kutusundan aşağı ok: sonuçlara geç.
            if focus == .search { focus = .browser }
        case .space:
            guard focus != .search else { return .ignored }
            togglePreview()
        case .escape:
            if isSearching {
                searchText = ""
            } else if selection != nil {
                selection = nil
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

    private func moveSelection(by delta: Int) {
        let items = activeItems
        guard !items.isEmpty else { return }

        let next: Int
        if let current = items.firstIndex(where: { $0.url == selection }) {
            next = min(max(current + delta, 0), items.count - 1)
        } else {
            next = 0
        }
        selection = items[next].url
    }

    // MARK: - Eylemler

    /// Çift tık / ⏎: klasöre gir, dosyayı varsayılan uygulamayla aç.
    /// "Sadece desk" modunda bir klasör açılırsa klasör görünümüne geçilir.
    private func activate(_ item: FileItem) {
        if item.isDirectory {
            searchText = ""
            if isDeskOnly { desks.activeDeskID = nil }
            browser.go(to: item.url)
            focus = .browser
        } else {
            NSWorkspace.shared.open(item.url)
        }
    }

    private func activateSelectionOrFirst() {
        let candidates = activeItems + visibleDeskFiles + browser.recents.items
        if let selected = candidates.first(where: { $0.url == selection }) {
            activate(selected)
        } else if let first = activeItems.first {
            activate(first)
        }
    }

    private func goBack() {
        if isSearching {
            searchText = ""
        } else if !isDeskOnly {
            browser.goBack()
        }
    }

    private func togglePreview() {
        previewURL = previewURL == nil ? selection : nil
    }
}
