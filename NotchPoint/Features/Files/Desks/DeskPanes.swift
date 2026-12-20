//
//  DeskPanes.swift
//  NotchPoint
//

import CoreGraphics
import Foundation

/// Sürüklenen desk baloncuğu bırakılınca ne olacağı.
nonisolated enum DeskDrop: Equatable, Sendable {
    /// Yeni bir sütun açılır; `columns` açıldıktan sonraki sütun sayısı.
    case insert(column: Int, columns: Int)
    /// O sütundaki desk'in yerine geçer; sürüklenen zaten ekrandaysa ikisi yer değiştirir.
    case place(column: Int, columns: Int)
}

/// Hangi desk'ler ekranda: biri ya da yan yana ikisi. Üçüncüsü denendi, geri alındı: ikisi açıkken sürüklenen
/// desk birinin yerine geçsin istenirken yanlarına ekleniyordu.
nonisolated struct DeskPanes: Equatable, Sendable {
    static let maxShown = 2

    /// Soldan sağa. Hiç desk yoksa boş.
    private(set) var shown: [UUID] = []

    /// Baloncuğa tıklama: bütün desk alanı onun olur.
    mutating func open(_ id: UUID) {
        shown = [id]
    }

    /// Yarıyı kapatır, kalanlar yerini paylaşır. Son desk kapanmaz.
    mutating func close(_ id: UUID) {
        if shown.count > 1 { shown.removeAll { $0 == id } }
    }

    // MARK: - Sürükleme

    /// Desk alanında bu noktaya bırakılırsa ne olur; hiçbir şey değişmeyecekse `nil`.
    func drop(of id: UUID, at point: CGPoint, in area: CGRect) -> DeskDrop? {
        guard area.contains(point) else { return nil }
        let inserts = !shown.contains(id) && shown.count < Self.maxShown
        let columns = shown.count + (inserts ? 1 : 0)
        let column = min(Int((point.x - area.minX) / area.width * CGFloat(columns)), columns - 1)

        if inserts { return .insert(column: column, columns: columns) }
        return shown[column] == id ? nil : .place(column: column, columns: columns)
    }

    mutating func apply(_ drop: DeskDrop, _ id: UUID) {
        switch drop {
        case .insert(let column, _):
            shown.insert(id, at: min(column, shown.count))
        case .place(let column, _):
            if let current = shown.firstIndex(of: id) {
                shown.swapAt(current, column)
            } else {
                shown[column] = id
            }
        }
    }

    // MARK: - Kenara açma

    enum Edge { case left, right }

    func isAtEdge(_ id: UUID, _ edge: Edge) -> Bool {
        (edge == .left ? shown.first : shown.last) == id
    }

    /// Sağ tık menüsü ve yeni desk: yer varsa kenara eklenir, yoksa kenardakinin yerine geçer.
    mutating func open(_ id: UUID, at edge: Edge) {
        if shown.contains(id) {
            shown.removeAll { $0 == id }
        } else if shown.count >= Self.maxShown {
            if edge == .left { shown.removeFirst() } else { shown.removeLast() }
        }
        shown.insert(id, at: edge == .left ? 0 : shown.count)
    }

    /// Silinmiş desk'leri ayıklar. Hiçbiri kalmazsa ilk iki desk yan yana açılır.
    mutating func reconcile(with desks: [UUID]) {
        shown.removeAll { !desks.contains($0) }
        if shown.isEmpty { shown = Array(desks.prefix(Self.maxShown)) }
    }

    /// Kayıttan.
    init(shown: [UUID] = []) {
        self.shown = Array(shown.prefix(Self.maxShown))
    }
}
