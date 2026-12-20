//
//  ListBubbles.swift
//  NotchPoint
//

import SwiftUI

/// Soldaki listede ne gösterileceği.
enum ListSource: Hashable {
    /// İnternetten inenler.
    case downloads
    /// Son açılanlar (Finder'ın "Son Kullanılanlar"ı gibi).
    case recent
    /// Favori klasörler ve diskler; birine girilince içindekiler.
    case folder
    /// Üçünün üstünden açılan arama; baloncuğu yok.
    case search

    var title: String {
        switch self {
        case .downloads: loc("Son indirilenler")
        case .recent: loc("Son kullanılanlar")
        case .folder: loc("Klasörler")
        case .search: loc("Ara")
        }
    }
}

/// Soldaki listeyi seçen baloncuklar: son indirilenler, son kullanılanlar, klasörler. Açık olana basınca liste kapanır.
struct ListBubbles: View {
    @Environment(FilesBrowser.self) private var browser
    let toggle: (ListSource) -> Void

    private static let size: CGFloat = 28

    var body: some View {
        HStack(spacing: 4) {
            bubble(.downloads, "arrow.down", .green, hasMark: browser.recents.newCount > 0)
            bubble(.recent, "clock", .purple)
            bubble(.folder, "folder.fill", .blue)
        }
    }

    private func bubble(_ source: ListSource, _ symbol: String, _ tint: Color, hasMark: Bool = false) -> some View {
        let isActive = browser.source == source
        return FilterBubble(
            title: source.title, tint: tint, isActive: isActive, hasMark: hasMark && !isActive, size: Self.size
        ) {
            toggle(source)
        } content: {
            FilterBubbleSymbol(symbol: symbol, tint: tint, isActive: isActive, size: Self.size)
        }
    }
}
