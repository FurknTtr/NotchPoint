//
//  FilesPaneArea.swift
//  NotchPoint
//

import SwiftUI

/// Baloncukların sağındaki alan: bir ya da yan yana iki sayfa. Aranırken sonuçlar klasör sayfasının
/// yerine gelir; yanında desk açıksa sonuçtan oraya sürüklenebilsin diye desk yerinde kalır.
struct FilesPaneArea: View {
    @Environment(FilesBrowser.self) private var browser

    let isSearching: Bool
    /// Verilen sayfada seçili dosya (başka sayfadaki seçim burada görünmez).
    let selection: (FilesSource?) -> URL?
    let actions: (FilesSource?) -> FileActions
    @Binding var columns: [FilesSource: Int]

    var body: some View {
        HStack(spacing: 8) {
            if isSearching {
                searchContent
            } else {
                ForEach(browser.panes.sources, id: \.self) { source in
                    pane(source)
                        .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Sayfa

    private func pane(_ source: FilesSource) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if browser.panes.isSplit { paneHeader(source) }
            content(of: source)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Boş yere tıklayınca da o sayfa etkin olur (yol çubuğu ona geçer).
        .background(Color.clear.contentShape(Rectangle()).onTapGesture { browser.activate(source) })
    }

    /// İki sayfa açıkken hangisinin hangisi olduğu ve kapatma düğmesi.
    private func paneHeader(_ source: FilesSource) -> some View {
        let look = BubbleLook(source, desks: browser.desks)
        let isActive = browser.activeSource == source

        return HStack(spacing: 5) {
            Image(systemName: look.symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(look.tint)
            Text(look.title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(isActive ? 0.85 : 0.5))
                .lineLimit(1)
            Spacer(minLength: 4)
            Button {
                withAnimation(.snappy) { browser.close(source) }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(.white.opacity(0.1)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(loc("Bu yarıyı kapat"))
        }
        .padding(.horizontal, 4)
        .frame(height: 16)
    }

    @ViewBuilder
    private func content(of source: FilesSource) -> some View {
        switch source {
        case .folder: folderContent(browser.folder, source)
        case .downloads: folderContent(browser.downloads, source)
        case .recent: recentContent
        case .desk(let id): deskContent(id)
        }
    }

    @ViewBuilder
    private func folderContent(_ folder: FolderModel, _ source: FilesSource) -> some View {
        if let errorMessage = folder.errorMessage {
            FilesEmptyState(symbol: "exclamationmark.triangle", text: errorMessage)
        } else if folder.items.isEmpty {
            FilesEmptyState(symbol: "tray", text: loc("Klasör boş"))
        } else {
            grid(folder.items, source)
        }
    }

    private var recentContent: some View {
        Group {
            if !browser.opened.items.isEmpty {
                grid(browser.opened.items, .recent)
            } else if browser.opened.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                FilesEmptyState(symbol: "clock", text: loc("Son açılan dosya yok"))
            }
        }
        // Sorgu sadece bu sayfa ekrandayken çalışır. Kısa bekleme: panel açılış animasyonu takılmasın.
        .task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            browser.opened.start()
        }
        .onDisappear { browser.opened.stop() }
    }

    private func grid(_ items: [FileItem], _ source: FilesSource) -> some View {
        FileGrid(items: items, selection: selection(source), actions: actions(source)) { columns[source] = $0 }
    }

    private func deskContent(_ id: UUID) -> some View {
        let source = FilesSource.desk(id)
        return DeskPane(
            deskID: id,
            selection: selection(source),
            actions: actions(source),
            emptyHint: browser.panes.isSplit ? loc("Buraya dosya sürükle") : loc("Desk boş — yukarıdan arayıp ekle"),
            onColumnsChange: { columns[source] = $0 }
        )
    }

    // MARK: - Arama

    @ViewBuilder
    private var searchContent: some View {
        let sources = browser.panes.sources
        let deskIDs = sources.compactMap(\.deskID)

        if deskIDs.count == sources.count {
            // Sadece desk açık: sonuçlar satırdaki + ile desk'e eklenir.
            results(addingTo: browser.desks.desks.filter { deskIDs.contains($0.id) })
        } else if deskIDs.isEmpty {
            results()
        } else {
            ForEach(sources, id: \.self) { source in
                if let id = source.deskID { deskContent(id) } else { results() }
            }
        }
    }

    private func results(addingTo targets: [Desk] = []) -> some View {
        FileSearchResults(
            results: browser.search.results,
            isSearching: browser.search.isSearching,
            selection: selection(nil),
            actions: actions(nil),
            deskTargets: targets,
            addToDesk: { item, deskID in browser.desks.add([item.url], to: deskID) },
            isInDesk: { item, deskID in browser.desks.contains(item.url, in: deskID) }
        )
        .frame(maxWidth: .infinity)
    }
}
