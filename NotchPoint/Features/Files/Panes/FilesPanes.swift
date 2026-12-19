//
//  FilesPanes.swift
//  NotchPoint
//

import CoreGraphics
import Foundation

/// Dosyalar sekmesinde gösterilebilen sayfalar (her biri bir baloncuk).
nonisolated enum FilesSource: Hashable, Sendable {
    /// Serbestçe gezilen klasör.
    case folder
    /// Son açılan dosyalar (Finder'ın "Son Kullanılanlar"ı gibi).
    case recent
    case downloads
    case desk(UUID)

    var deskID: UUID? {
        if case .desk(let id) = self { id } else { nil }
    }
}

/// Baloncuğun bırakıldığı yarı.
nonisolated enum PaneSide: Hashable, Sendable {
    case left, right

    /// Noktanın düştüğü yarı; alanın dışındaysa `nil`.
    static func at(_ point: CGPoint, in area: CGRect) -> PaneSide? {
        guard area.contains(point) else { return nil }
        return point.x < area.midX ? .left : .right
    }
}

/// Ekranda ne açık: tek sayfa ya da yan yana iki sayfa. Aynı sayfa iki yarıda birden olamaz.
nonisolated struct FilesPanes: Equatable, Sendable {
    /// Soldan sağa, 1 veya 2 sayfa.
    private(set) var sources: [FilesSource] = [.folder]

    var isSplit: Bool { sources.count == 2 }

    /// Baloncuğa tıklama: bütün sayfa onunla açılır.
    mutating func open(_ source: FilesSource) {
        sources = [source]
    }

    /// Baloncuğu bir yarıya bırakma. Tek sayfa açıksa yanına oturur; iki sayfa açıksa o yarının yerine
    /// geçer, öbür yarıdaysa ikisi yer değiştirir.
    mutating func open(_ source: FilesSource, on side: PaneSide) {
        guard accepts(source, on: side) else { return }
        let index = side == .left ? 0 : 1
        if !isSplit {
            sources.insert(source, at: index)
        } else if sources.contains(source) {
            sources.swapAt(0, 1)
        } else {
            sources[index] = source
        }
    }

    /// Bırakınca bir şey değişecek mi (değişmeyecekse yarı vurgulanmaz).
    func accepts(_ source: FilesSource, on side: PaneSide) -> Bool {
        guard isSplit else { return sources != [source] }
        return sources[side == .left ? 0 : 1] != source
    }

    /// Yarıyı kapatır, öbürü bütün sayfa olur.
    mutating func close(_ source: FilesSource) {
        guard isSplit else { return }
        sources.removeAll { $0 == source }
    }

    /// Sayfanın yerine başkasını koyar; yenisi zaten açıksa eskisi sadece kapanır.
    mutating func replace(_ old: FilesSource, with new: FilesSource) {
        guard let index = sources.firstIndex(of: old), old != new else { return }
        if sources.contains(new) {
            sources.remove(at: index)
        } else {
            sources[index] = new
        }
    }

    /// Silinen desk'in sayfası kalkar; başka sayfa yoksa klasöre dönülür.
    mutating func remove(_ source: FilesSource) {
        sources.removeAll { $0 == source }
        if sources.isEmpty { sources = [.folder] }
    }
}
