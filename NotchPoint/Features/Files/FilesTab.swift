//
//  FilesTab.swift
//  NotchPoint
//

import AppKit
import QuickLook
import SwiftUI

/// Dosyalar sekmesi: solda bir dosya listesi (son indirilenler, son kullanılanlar, klasörler), sağda desk'ler.
/// Liste kapatılınca sekmenin tamamı desk'lere kalır. Dosyalar listeden desk'e, desk'ten desk'e ve başka uygulamalara sürüklenir.
///
/// Klavye: ↑↓ listede gez · → desk'lere, ← listeye geç · ⏎ / ⌘↓ aç · ⌫ / ⌘↑ geri · boşluk Quick Look ·
/// Esc temizle · harf yazmaya başlamak aramayı açar. En üstte ↑ (veya temizlenecek bir şey yokken Esc)
/// sekme çubuğuna çıkar (`NotchKeyboard`).
struct FilesTab: View {
    /// Seçimin durduğu yer (aynı dosya hem listede hem desk'te olabilir).
    private enum Area: Hashable {
        case list, desk(UUID)
    }

    @Environment(FilesBrowser.self) private var browser
    private let settings = AppSettings.shared

    @State private var searchText = ""
    @State private var searchScope: FileSearchScope = .everywhere
    @State private var selection: URL?
    @State private var area: Area = .list
    @State private var preview = QuickPreview()
    @State private var width: CGFloat = 0
    @State private var bubbleDrag = BubbleDrag()
    @State private var renamingDesk: UUID?
    @FocusState private var focus: FilesFocus?

    private var desks: DeskStore { browser.desks }
    private var isLarge: Bool { settings.panelSize(for: .files) == .large }
    private var listWidth: CGFloat { isLarge ? 280 : 218 }
    private static let listSpacing: CGFloat = 10

    /// Bir desk'in (animasyon bitince) alacağı genişliğe göre ızgarası.
    private var deskMetrics: DeskGridMetrics {
        let area = width - (browser.source == nil ? 0 : listWidth + Self.listSpacing)
        return DeskGridMetrics(paneWidth: DeskArea.paneWidth(in: area, count: desks.panes.shown.count))
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                ListSelector(toggle: toggleList)
                DeskBalls(drag: bubbleDrag, renamingID: $renamingDesk)
            }
            .frame(height: 26)
            // Desk adının etiketi aşağı taşıyor; desk'in altında kalmasın.
            .zIndex(1)

            HStack(spacing: Self.listSpacing) {
                if browser.source != nil {
                    VStack(spacing: 4) {
                        ListTitle(
                            searchText: $searchText,
                            searchScope: $searchScope,
                            focus: $focus,
                            onOpenSearch: openSearch,
                            onSubmitSearch: activateSelectionOrFirst,
                            onCancelSearch: cancelSearch
                        )
                        if browser.source == .recent, browser.opened.desktop.isMissing {
                            DesktopAccessRow(access: browser.opened.desktop, openSettings: browser.folder.openPrivacySettings)
                        }
                        list
                            .frame(maxHeight: .infinity)
                    }
                    .frame(width: listWidth)
                    .transition(.opacity.combined(with: .move(edge: .leading)))
                }

                DeskArea(
                    selection: { area == .desk($0) ? selection : nil },
                    actions: actions(inDesk:),
                    metrics: deskMetrics,
                    drag: bubbleDrag,
                    renamingID: $renamingDesk
                )
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(BubbleDrag.space)) } action: {
                    bubbleDrag.deskArea = $0
                }
            }
            .frame(maxHeight: .infinity)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .overlay { DeskDropHint(drag: bubbleDrag) }
        .overlay { BubbleDragGhost(drag: bubbleDrag) }
        .coordinateSpace(.named(BubbleDrag.space))
        .focusable()
        .focused($focus, equals: .browser)
        .focusEffectDisabled()
        .onKeyPress(phases: .down, action: handleKey)
        .quickLookPreview($preview.url, in: preview.urls)
        .onChange(of: preview.url) { _, url in
            guard let url else { return }
            browser.markSeen(url)
            // Önizlemede ← → ile geçilen dosya panelde de seçili olsun.
            selection = url
        }
        .onChange(of: settings.favoriteFolderPaths) { browser.places.refresh() }
        // Desk adı yazıldı: klavye sekmeye geri dönsün.
        .onChange(of: renamingDesk) { if renamingDesk == nil, focus != .search { focus = .browser } }
        .onChange(of: searchText) { runSearch() }
        .onChange(of: searchScope) { runSearch() }
        .onChange(of: browser.source) { clearListSelection() }
        .onChange(of: browser.kind) { clearListSelection() }
        .onChange(of: browser.folder.currentURL) { clearListSelection() }
        // Liste sadece sekme görünürken güncellenir; kapalıyken biriken tek seferde işlenir.
        // Sekme geçiş/panel açılış animasyonu bitsin diye kısa bir bekleme: bu işler ana iş
        // parçacığında anlık yük oluşturup animasyonu (sekme vurgusunu) takıltıyordu.
        .task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            browser.recents.setVisible(true)
            browser.places.refresh()
        }
        .onDisappear {
            preview.close()
            browser.recents.setVisible(false)
            // Yazılan metin panel kapanınca gider; boş arama açık kalmasın.
            browser.closeSearch()
            browser.search.cancel()
            browser.forgetFolder()
        }
        // Sekme çubuğundan ↓ / ⏎ ile inilince liste odak alır, seçili yoksa ilk öğe seçilir.
        .onChange(of: NotchKeyboard.shared.contentFocusRequest) {
            focus = .browser
            if selection == nil { move(by: 0) }
        }
    }

    // MARK: - Liste

    @ViewBuilder
    private var list: some View {
        let items = browser.listItems

        Group {
            switch browser.source {
            case .downloads where items.isEmpty && browser.kind != .all,
                 .recent where items.isEmpty && browser.kind != .all,
                 .folder where items.isEmpty && browser.kind != .all:
                FilesEmptyState(symbol: "line.3.horizontal.decrease", text: loc("Bu türde dosya yok"))
            case .downloads where items.isEmpty:
                FilesEmptyState(symbol: "arrow.down", text: loc("Son 30 günde inen dosya yok"))
            case .recent where items.isEmpty:
                emptyList(isLoading: browser.opened.isLoading, "clock", loc("Son kullanılan dosya yok"))
            case .folder where browser.folder.errorMessage != nil:
                if browser.folder.isAccessDenied {
                    FilesEmptyState(symbol: "lock", text: browser.folder.errorMessage ?? "",
                                    action: (loc("Sistem Ayarları'nda izin ver"), browser.folder.openPrivacySettings))
                } else {
                    FilesEmptyState(symbol: "exclamationmark.triangle", text: browser.folder.errorMessage ?? "")
                }
            case .folder where items.isEmpty:
                FilesEmptyState(symbol: "tray", text: loc("Klasör boş"))
            case .search where items.isEmpty:
                emptyList(
                    isLoading: browser.search.isSearching, "magnifyingglass",
                    isSearching ? loc("Sonuç yok") : loc("Dosya adı yaz")
                )
            default:
                FileList(
                    items: items,
                    selection: area == .list ? selection : nil,
                    actions: listActions,
                    detail: detail(of:),
                    isNew: browser.isNew,
                    quickAdd: quickAdd
                )
                // Başka listeye veya klasöre geçince baştan başlasın, eski kaydırma yerinde kalmasın.
                .id(browser.source == .folder ? browser.folder.currentURL : nil)
                .id(browser.source)
            }
        }
        // Son açılanlar sorgusu sadece o liste ekrandayken çalışır.
        .task(id: browser.source) {
            guard browser.source == .recent else { return }
            browser.opened.start()
        }
        .onChange(of: browser.source) { old, _ in
            if old == .recent { browser.opened.stop() }
        }
        .onDisappear { browser.opened.stop() }
    }

    @ViewBuilder
    private func emptyList(isLoading: Bool, _ symbol: String, _ text: String) -> some View {
        if isLoading {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            FilesEmptyState(symbol: symbol, text: text)
        }
    }

    /// Satırın sağındaki kısa bilgi.
    private func detail(of item: FileItem) -> String {
        switch browser.source {
        case .downloads: browser.recents.dates[item.url]?.shortAge() ?? ""
        case .recent: browser.opened.dates[item.url]?.shortAge() ?? ""
        case .folder: item.date.shortAge()
        case nil: ""
        case .search: FileManager.default.displayName(atPath: item.url.deletingLastPathComponent().normalizedPath)
        }
    }

    private func toggleList(_ source: ListSource) {
        searchText = ""
        // Sadece açılıp kapanırken hareket var. Listeden listeye geçiş anında: ikisi birden görünüp üst üste biniyordu.
        let changesWidth = browser.source == nil || browser.source == source
        withAnimation(changesWidth ? .snappy : nil) { browser.toggle(source) }
        focus = .browser
    }

    // MARK: - Arama

    private var isSearching: Bool {
        browser.source == .search && !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func openSearch() {
        withAnimation(.snappy) { browser.openSearch() }
        searchScope = browser.canSearchFolder ? .currentFolder : .everywhere
        focus = .search
    }

    private func runSearch() {
        clearListSelection()
        let folder = browser.canSearchFolder && searchScope == .currentFolder ? browser.folder.currentURL : nil
        browser.search.search(searchText, in: folder)
    }

    private func cancelSearch() {
        searchText = ""
        withAnimation(.snappy) { browser.closeSearch() }
        focus = .browser
    }

    // MARK: - Dosya eylemleri

    private var quickAdd: QuickAdd? {
        desks.panes.shown.first.flatMap(desks.desk).map { desk in
            QuickAdd(
                deskName: desk.name,
                contains: { desks.contains($0.url, in: desk.id) },
                add: { item in
                    browser.markSeen(item.url)
                    desks.add([item], to: desk.id)
                }
            )
        }
    }

    private var listActions: FileActions {
        FileActions(
            // Yerler listesinde tek tık yeter, dosya seçilmiyor.
            select: { browser.showsPlaces ? activate($0) : select($0, in: .list) },
            activate: activate,
            preview: { openPreview(of: $0, in: .list) },
            deskTargets: desks.desks,
            addToDesk: { item, deskID in
                browser.markSeen(item.url)
                desks.add([item], to: deskID)
            },
            dragProvider: { item in
                browser.markSeen(item.url)
                return DeskDrag.provider(for: item)
            }
        )
    }

    private func actions(inDesk deskID: UUID) -> FileActions {
        FileActions(
            select: { select($0, in: .desk(deskID)) },
            activate: activate,
            preview: { openPreview(of: $0, in: .desk(deskID)) },
            removeFromDesk: { desks.remove($0.url, from: deskID) }
        )
    }

    private func select(_ item: FileItem, in area: Area) {
        selection = item.url
        self.area = area
        if focus != .search { focus = .browser }
    }

    private func clearListSelection() {
        if area == .list { selection = nil }
    }

    /// Çift tık / ⏎: klasöre gir (soldaki listede), dosyayı varsayılan uygulamayla aç.
    private func activate(_ item: FileItem) {
        if let directory = item.resolvedDirectory() {
            searchText = ""
            // Desk'teki klasöre girince kapalı liste açılabilir.
            withAnimation(.snappy) { browser.enter(directory) }
            focus = .browser
        } else {
            browser.markSeen(item.url)
            NSWorkspace.shared.open(item.url)
        }
    }

    private func activateSelectionOrFirst() {
        let items = items(in: area)
        if let target = items.first(where: { $0.url == selection }) ?? browser.listItems.first {
            activate(target)
        }
    }

    private func openPreview(of item: FileItem, in area: Area) {
        select(item, in: area)
        preview.open(item.url, in: items(in: area).map(\.url))
    }

    // MARK: - Klavye

    /// Klavyedeki ⌫ tuşu 127 koduyla geliyor; `KeyEquivalent.delete` ise 8, o yüzden hiç eşleşmiyor.
    private static let backspace = KeyEquivalent("\u{7F}")

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        // Tuşlar odaktaki kutudan önce buraya geliyor; desk adı yazılırken hepsi kutuya kalsın.
        guard renamingDesk == nil else { return .ignored }
        if preview.isOpen { return handlePreviewKey(press) }
        let command = press.modifiers.contains(.command)

        switch press.key {
        case .upArrow where command, Self.backspace:
            guard focus != .search else { return .ignored }
            browser.goBack()
        case .downArrow where command, .return:
            activateSelectionOrFirst()
        case .leftArrow:
            guard focus != .search else { return .ignored }
            moveSideways(by: -1)
        case .rightArrow:
            guard focus != .search else { return .ignored }
            moveSideways(by: 1)
        case .upArrow:
            // Arama kutusunda veya en üst satırda: sekme çubuğuna çık.
            if focus == .search || isAtTopRow {
                NotchKeyboard.shared.focusTabBar()
            } else {
                move(by: -rowStep)
            }
        case .downArrow:
            // Arama kutusundan aşağı ok: sonuçlara geç.
            if focus == .search {
                area = .list
                focus = .browser
            }
            move(by: rowStep)
        case .space:
            guard focus != .search else { return .ignored }
            if let item = selectedIndex.map({ items(in: area)[$0] }) { openPreview(of: item, in: area) }
        case .escape:
            if browser.source == .search {
                cancelSearch()
            } else if selection != nil {
                selection = nil
                area = .list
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

    /// Önizleme açıkken: boşluk / Esc kapatır, oklar önceki ve sonraki dosyaya geçer.
    private func handlePreviewKey(_ press: KeyPress) -> KeyPress.Result {
        switch press.key {
        case .space, .escape: preview.close()
        case .leftArrow, .upArrow: preview.step(by: -1)
        case .rightArrow, .downArrow: preview.step(by: 1)
        default: break
        }
        return .handled
    }

    /// Listedeyken harf/rakam yazılırsa aramaya yönlendir.
    private func startSearchIfTyping(_ press: KeyPress) -> KeyPress.Result {
        guard focus != .search,
              press.modifiers.subtracting(.shift).isEmpty,
              let character = press.characters.first,
              character.isLetter || character.isNumber
        else { return .ignored }

        openSearch()
        searchText += press.characters
        return .handled
    }

    private func items(in area: Area) -> [FileItem] {
        switch area {
        case .list: browser.listItems
        case .desk(let id): desks.files(in: id)
        }
    }

    private var selectedIndex: Int? {
        items(in: area).firstIndex { $0.url == selection }
    }

    /// ↑↓ ile atlanan öğe sayısı.
    private var rowStep: Int {
        area == .list ? 1 : deskMetrics.columns
    }

    /// Seçim yok ya da ilk satırda: yukarıda başka öğe kalmadı.
    private var isAtTopRow: Bool {
        selectedIndex.map { $0 < rowStep } ?? true
    }

    private func move(by delta: Int) {
        let items = items(in: area)
        if let current = selectedIndex {
            select(items[min(max(current + delta, 0), items.count - 1)], in: area)
        } else if let area = filledAreas.first {
            select(self.items(in: area)[0], in: area)
        }
    }

    /// ← →: desk'in içinde yan hücreye; satır bitince yandaki desk'e, en soldan listeye geçer.
    private func moveSideways(by delta: Int) {
        if area != .list, let current = selectedIndex {
            let column = current % rowStep
            let isInside = delta > 0
                ? column < rowStep - 1 && current + 1 < items(in: area).count
                : column > 0
            if isInside { return move(by: delta) }
        }

        let areas = filledAreas
        guard selection != nil, let index = areas.firstIndex(of: area) else { return move(by: 0) }
        guard areas.indices.contains(index + delta) else { return }
        select(items(in: areas[index + delta])[0], in: areas[index + delta])
    }

    /// İçinde dosya olan alanlar, soldan sağa (kapalı liste boş sayılır).
    private var filledAreas: [Area] {
        ([Area.list] + desks.panes.shown.map(Area.desk)).filter { !items(in: $0).isEmpty }
    }
}
