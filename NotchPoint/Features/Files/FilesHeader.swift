//
//  FilesHeader.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Dosyalar sekmesinin başlığı:
/// konum menüsü · geri · yol çubuğu │ desk sekmeleri · (desk modu) · arama · Finder'da aç.
struct FilesHeader: View {
    @Environment(FilesBrowser.self) private var browser

    @Binding var searchText: String
    @Binding var searchScope: FileSearchScope
    var focus: FocusState<FilesFocus?>.Binding
    let isSearching: Bool
    let onSubmitSearch: () -> Void

    private var desks: DeskStore { browser.desks }
    private var isDeskOpen: Bool { desks.activeDeskID != nil }
    /// "Sadece desk" / "iki desk" modunda klasör görünmez; yol çubuğu klasöre dönmek için kullanılır.
    private var isDeskOnly: Bool { desks.hidesFolder }

    /// Büyük panelde başlıkta yer var: yol çubuğu kısaltılmaz, öğe sayısı her zaman görünür.
    private var isLarge: Bool { AppSettings.shared.panelSize(for: .files) == .large }

    var body: some View {
        HStack(spacing: 6) {
            locationMenu

            if isSearching {
                if isDeskOnly {
                    Text(loc("Her yerde"))
                        .font(.system(size: 12, weight: .semibold))
                } else {
                    scopePicker
                }
                countText(loc("\(browser.search.results.count) sonuç"))
            } else {
                if browser.canGoBack, !isDeskOnly {
                    iconButton("chevron.left", help: loc("Üst klasör (⌫)"), action: browser.goBack)
                }
                breadcrumb
                    .opacity(isDeskOnly ? 0.6 : 1)
                if isLarge || desks.desks.isEmpty {
                    countText(loc("\(browser.items.count) öğe"))
                }
            }

            Rectangle()
                .fill(.white.opacity(0.2))
                .frame(width: 1, height: 14)

            DeskTabs()
                .layoutPriority(1)

            Spacer(minLength: 8)

            deskLayoutPicker

            searchField
                .frame(width: isLarge ? 200 : 160)

            if !isDeskOnly, let currentURL = browser.currentURL {
                iconButton("arrow.up.forward.app", help: loc("Finder'da aç")) {
                    NSWorkspace.shared.open(currentURL)
                }
            }
        }
        .foregroundStyle(.white.opacity(0.85))
        .frame(height: 22)
    }

    /// Klasöre git; "sadece desk" modundaysak klasör görünümüne geri dön.
    private func goToFolder(_ url: URL) {
        if isDeskOnly { desks.activeDeskID = nil }
        browser.go(to: url)
    }

    // MARK: - Desk modu

    /// Desk görünümü: sadece desk (arayıp ekle), klasörle yan yana (sürükle),
    /// iki desk yan yana (aralarında taşı — sadece 2 desk varken).
    /// Her zaman görünür; klasör görünümündeyken bir moda basmak son açılan desk'i o modda açar.
    /// Hiç desk yoksa soluk ve tıklanamaz.
    private var deskLayoutPicker: some View {
        let hasDesks = !desks.desks.isEmpty

        return HStack(spacing: 2) {
            layoutButton(.deskOnly, symbol: "rectangle", help: loc("Sadece desk: arayıp ekle"))
            layoutButton(.sideBySide, symbol: "rectangle.split.2x1", help: loc("Klasörle yan yana: sürükleyip ekle"))
            if desks.desks.count == 2 {
                layoutButton(.twoDesks, symbol: "tray.2", help: loc("İki desk yan yana: aralarında taşı"))
            }
        }
        .padding(2)
        .background(Capsule().fill(.white.opacity(0.08)))
        .disabled(!hasDesks)
        .opacity(hasDesks ? 1 : 0.4)
        .help(hasDesks ? "" : loc("Önce bir desk oluştur"))
    }

    private func layoutButton(_ layout: DeskLayout, symbol: String, help: String) -> some View {
        // Klasör görünümündeyken hiçbir mod seçili görünmez.
        let isSelected = isDeskOpen && desks.effectiveLayout == layout
        return Button {
            desks.open(in: layout)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 22, height: 18)
                .foregroundStyle(isSelected ? .white : .white.opacity(0.5))
                .background(Capsule().fill(isSelected ? .white.opacity(0.16) : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Konum menüsü

    /// Finder kenar çubuğu gibi: başlangıç klasörü, favoriler ve diskler.
    private var locationMenu: some View {
        Menu {
            if let rootURL = browser.rootURL {
                Button {
                    goToFolder(rootURL)
                } label: {
                    Label(loc("Başlangıç: \(displayName(of: rootURL))"), systemImage: "star")
                }
            }

            Section(loc("Favoriler")) {
                ForEach(browser.locations.favorites(from: AppSettings.shared.favoriteFolderPaths)) { location in
                    Button {
                        goToFolder(location.url)
                    } label: {
                        Label(location.name, systemImage: location.symbol)
                    }
                }
            }

            Section(loc("Konumlar")) {
                ForEach(browser.locations.volumes) { location in
                    Button {
                        goToFolder(location.url)
                    } label: {
                        Label(location.name, systemImage: location.symbol)
                    }
                }
            }
        } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(loc("Konumlar"))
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
        .help(scope == .currentFolder ? loc("\(displayName(of: browser.currentURL)) ve alt klasörleri") : loc("Tüm ev klasörün ve Uygulamalar"))
    }

    // MARK: - Yol çubuğu

    /// Uzun yollarda: kök › … › son klasörler. Her parça tıklanabilir.
    /// Büyük panelde 4 seviyeye kadar kısaltmadan; Orta'da desk varken sadece 2 parça.
    /// "Sadece desk" modunda son parça da tıklanabilir ve klasör görünümüne döndürür.
    private var breadcrumb: some View {
        let crumbs = browser.breadcrumb
        let maxShown = isLarge ? 4 : (desks.desks.isEmpty ? 3 : 2)
        let shown: [URL?] = crumbs.count > maxShown
            ? [crumbs[0], nil] + crumbs.suffix(maxShown - 1)
            : crumbs

        return HStack(spacing: 3) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, url in
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.35))
                }

                if let url {
                    let name = FileManager.default.displayName(atPath: url.path(percentEncoded: false))
                    if url == crumbs.last, !isDeskOnly {
                        Text(name)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                    } else {
                        Button(name) { goToFolder(url) }
                            .buttonStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                    }
                } else {
                    Text("…")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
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
