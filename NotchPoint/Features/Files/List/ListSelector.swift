//
//  ListSelector.swift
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

/// Soldaki listeyi seçen üçlü. Adları altındaki başlıkta yazar, düğmeler sabit enlidir: adları burada açılınca yandaki
/// düğmeler kayıyor, basılan yer değişiyordu. Açık olana basınca liste kapanır.
struct ListSelector: View {
    @Environment(FilesBrowser.self) private var browser
    let toggle: (ListSource) -> Void

    var body: some View {
        HStack(spacing: 0) {
            button(.downloads, "arrow.down", .softGreen)
            button(.recent, "clock", .softPurple)
            button(.folder, "folder.fill", .softBlue)
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.08)))
    }

    private func button(_ source: ListSource, _ symbol: String, _ tint: Color) -> some View {
        let isActive = browser.selectedList == source
        let hasNew = !isActive && (source == .downloads && browser.recents.newCount > 0
            || source == .recent && !browser.captures.unseen.isEmpty)

        return Button { toggle(source) } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                // Başka listedeyken yeni inen ya da yeni ekran görüntüsü / kaydı var.
                .overlay(alignment: .topTrailing) {
                    if hasNew { Circle().fill(.green).frame(width: 5, height: 5).offset(x: 4, y: -2) }
                }
                .foregroundStyle(tint)
                .frame(width: 34, height: 22)
                .background {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(.white.opacity(isActive ? 0.1 : 0))
                        .strokeBorder(.white.opacity(isActive ? 0.85 : 0), lineWidth: 1.5)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(source.title)
    }
}
