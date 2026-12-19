//
//  FilesHeader.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Dosyalar sekmesinin başlığı: geri · yol çubuğu · yolu kopyala · Finder'da aç (veya açık sayfanın adı) │ desk baloncukları · arama.
struct FilesHeader: View {
    @Environment(FilesBrowser.self) private var browser

    @Binding var searchText: String
    @Binding var searchScope: FileSearchScope
    var focus: FocusState<FilesFocus?>.Binding
    let isSearching: Bool
    let drag: BubbleDrag
    let onSubmitSearch: () -> Void

    /// Büyük panelde başlıkta yer var: yol çubuğu kısaltılmaz.
    private var isLarge: Bool { AppSettings.shared.panelSize(for: .files) == .large }

    var body: some View {
        let folder = browser.shownFolder

        HStack(spacing: 6) {
            if isSearching {
                if folder == nil {
                    Text(loc("Her yerde"))
                        .font(.system(size: 12, weight: .semibold))
                } else {
                    scopePicker
                }
                countText(loc("\(browser.search.results.count) sonuç"))
            } else if let folder {
                if folder.canGoBack {
                    iconButton("chevron.left", help: loc("Üst klasör (⌫)"), action: folder.goBack)
                }
                breadcrumb(of: folder)
                countText(loc("\(folder.items.count) öğe"))
                // Yolun yanında: sağda dursaydı klasör olmayan sayfalarda kaybolup baloncukları kaydırırdı.
                if let currentURL = folder.currentURL {
                    CopyPathButton(url: currentURL)
                    iconButton("arrow.up.forward.app", help: loc("Finder'da aç")) {
                        NSWorkspace.shared.open(currentURL)
                    }
                }
            } else {
                paneTitle
            }

            Spacer(minLength: 8)

            DeskBubbles(drag: drag)

            searchField
                .frame(width: isLarge ? 200 : 160)
        }
        .foregroundStyle(.white.opacity(0.85))
        .frame(height: 24)
    }

    /// Klasör açık değilken yol yerine sayfanın adı: "Son açılanlar", "Desk 2".
    private var paneTitle: some View {
        HStack(spacing: 6) {
            Text(BubbleLook(browser.activeSource, desks: browser.desks).title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
            countText(loc("\(browser.items(in: browser.activeSource).count) öğe"))
        }
    }

    // MARK: - Arama kapsamı

    private var scopePicker: some View {
        HStack(spacing: 2) {
            scopeButton(loc("Bu klasör"), scope: .currentFolder)
            scopeButton(loc("Her yer"), scope: .everywhere)
        }
        .padding(2)
        .background(Capsule().fill(.white.opacity(0.08)))
    }

    private func scopeButton(_ title: String, scope: FileSearchScope) -> some View {
        let isSelected = searchScope == scope
        return Button {
            searchScope = scope
        } label: {
            Text(title)
                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                .padding(.horizontal, 8)
                .frame(height: 18)
                .foregroundStyle(isSelected ? .white : .white.opacity(0.55))
                .background(Capsule().fill(isSelected ? .white.opacity(0.16) : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(scope == .currentFolder ? loc("\(displayName(of: browser.shownFolder?.currentURL)) ve alt klasörleri") : loc("Tüm ev klasörün ve Uygulamalar"))
    }

    // MARK: - Yol çubuğu

    /// Sadece bulunulan klasör ve bir üstü; tam yol yanındaki düğmeyle kopyalanır, yukarısına geri okuyla çıkılır.
    private func breadcrumb(of folder: FolderModel) -> some View {
        let crumbs = folder.breadcrumb.suffix(2)

        return HStack(spacing: 3) {
            if crumbs.count == 2, let parent = crumbs.first {
                Button(displayName(of: parent)) { folder.go(to: parent) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.35))
            }
            Text(displayName(of: crumbs.last))
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                // Yer darsa önce üst klasörün adı kısalsın.
                .layoutPriority(1)
        }
    }

    // MARK: - Arama

    private var searchField: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))

            TextField(loc("Dosya ara"), text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 11))
                .focused(focus, equals: .search)
                .onSubmit(onSubmitSearch)
                .onKeyPress(.escape) {
                    searchText = ""
                    focus.wrappedValue = .browser
                    return .handled
                }

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(Capsule().fill(.white.opacity(0.1)))
    }

    // MARK: - Yardımcılar

    private func displayName(of url: URL?) -> String {
        guard let url else { return "" }
        return FileManager.default.displayName(atPath: url.path(percentEncoded: false))
    }

    private func countText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.45))
            .lineLimit(1)
            .fixedSize()
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// Klasörün tam yolunu panoya kopyalar; kısa bir an onay işareti gösterir.
private struct CopyPathButton: View {
    let url: URL
    @State private var isCopied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.normalizedPath, forType: .string)
            isCopied = true
        } label: {
            Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isCopied ? Color.green : .white.opacity(0.85))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(loc("Yolu kopyala: \(url.normalizedPath)"))
        .task(id: isCopied) {
            guard isCopied else { return }
            try? await Task.sleep(for: .seconds(1.2))
            isCopied = false
        }
        .onChange(of: url) { isCopied = false }
    }
}
