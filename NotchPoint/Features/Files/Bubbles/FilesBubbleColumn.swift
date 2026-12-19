//
//  FilesBubbleColumn.swift
//  NotchPoint
//

import SwiftUI

/// Soldaki baloncuklar: son açılanlar, klasörler, indirilenler ve diğer yerlerin menüsü.
struct FilesBubbleColumn: View {
    @Environment(FilesBrowser.self) private var browser
    let drag: BubbleDrag

    var body: some View {
        VStack(spacing: 6) {
            ForEach([FilesSource.recent, .folder, .downloads], id: \.self) { source in
                FilesBubble(source: source, drag: drag)
                    .contextMenu { OpenOnSideButtons(source: source) }
            }
            locationMenu
            Spacer(minLength: 0)
        }
    }

    /// Üç nokta: başlangıç klasörü, favoriler ve diskler.
    private var locationMenu: some View {
        Menu {
            if let rootURL = browser.rootURL, !browser.startsInDownloads {
                locationButton(loc("Başlangıç: \(FileLocations.location(for: rootURL).name)"), "star", rootURL)
            }

            Section(loc("Favoriler")) {
                ForEach(browser.locations.favorites(from: AppSettings.shared.favoriteFolderPaths)) { location in
                    locationButton(location.name, location.symbol, location.url)
                }
            }

            Section(loc("Konumlar")) {
                ForEach(browser.locations.volumes) { location in
                    locationButton(location.name, location.symbol, location.url)
                }
            }
        } label: {
            BubbleFace(tint: .gray, isActive: false) {
                FilterBubbleSymbol(symbol: "ellipsis", tint: Color(white: 0.8), isActive: false)
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(loc("Diğer klasörler"))
    }

    private func locationButton(_ title: String, _ symbol: String, _ url: URL) -> some View {
        Button(title, systemImage: symbol) {
            withAnimation(.snappy) { browser.openLocation(url) }
        }
    }
}
