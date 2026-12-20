//
//  ListTitle.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Listenin başlığı: solda büyüteç, sonra listenin (veya klasörün) adı. Büyütece basınca yerine yazı kutusu gelir.
struct ListTitle: View {
    @Environment(FilesBrowser.self) private var browser

    @Binding var searchText: String
    @Binding var searchScope: FileSearchScope
    var focus: FocusState<FilesFocus?>.Binding
    let onOpenSearch: () -> Void
    let onSubmitSearch: () -> Void
    let onCancelSearch: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            if browser.source == .search {
                searchField
                if browser.canSearchFolder { scopeButton }
            } else {
                iconButton("magnifyingglass", help: loc("Dosya ara"), action: onOpenSearch)
                if let url = browser.source == .folder ? browser.folder.currentURL : nil {
                    iconButton("chevron.left", help: loc("Geri (⌫)"), action: browser.goBack)
                    title(displayName(of: url))
                    Spacer(minLength: 4)
                    CopyPathButton(url: url)
                } else {
                    title(browser.source?.title ?? "")
                    Spacer(minLength: 4)
                    if browser.source == .downloads { newCount }
                }
            }
        }
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 4)
        .frame(height: 20)
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .truncationMode(.middle)
    }

    /// Basınca hepsi görülmüş sayılır.
    @ViewBuilder
    private var newCount: some View {
        let count = browser.recents.newCount
        if count > 0 {
            Button(loc("\(count) yeni")) {
                withAnimation(.snappy) { browser.recents.seen.markAllSeen() }
            }
            .buttonStyle(.plain)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.green)
            .help(loc("Hepsini görüldü say"))
        }
    }

    // MARK: - Arama

    private var searchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
            TextField(loc("Dosya ara"), text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 11))
                .focused(focus, equals: .search)
                .onSubmit(onSubmitSearch)
                .onKeyPress(.escape) {
                    onCancelSearch()
                    return .handled
                }
            Button(action: onCancelSearch) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .buttonStyle(.plain)
            .help(loc("Aramayı kapat"))
        }
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background(Capsule().fill(.white.opacity(0.1)))
    }

    /// Klasördeyken açılan aramada: sadece o klasör ↔ her yer.
    private var scopeButton: some View {
        let isFolder = searchScope == .currentFolder
        return Button {
            searchScope = isFolder ? .everywhere : .currentFolder
        } label: {
            Text(isFolder ? displayName(of: browser.folder.currentURL) : loc("Her yer"))
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 7)
                .frame(height: 20)
                .frame(maxWidth: 80)
                .foregroundStyle(isFolder ? .blue : .white.opacity(0.7))
                .background(Capsule().fill(isFolder ? .blue.opacity(0.22) : .white.opacity(0.1)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(isFolder ? loc("Sadece bu klasörde arıyor. Basınca her yerde arar.") : loc("Her yerde arıyor. Basınca sadece bu klasörde arar."))
    }

    // MARK: - Yardımcılar

    private func displayName(of url: URL?) -> String {
        guard let url else { return "" }
        return FileManager.default.displayName(atPath: url.path(percentEncoded: false))
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 18, height: 20)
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
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(isCopied ? Color.green : .white.opacity(0.85))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 18, height: 20)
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
