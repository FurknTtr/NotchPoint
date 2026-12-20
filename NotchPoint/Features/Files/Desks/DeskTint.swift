//
//  DeskTint.swift
//  NotchPoint
//

import SwiftUI

/// Desk'lerin noktasının rengi. Renk sadece noktada: hapların ve düğmelerin kendisi boyanınca sekme neon gibi parlıyordu.
enum DeskTint: String, CaseIterable {
    case orange, blue, purple, green, pink, yellow, teal, brown

    var color: Color {
        switch self {
        case .orange: .softOrange
        case .blue: .softBlue
        case .purple: .softPurple
        case .green: .softGreen
        case .pink: .softPink
        case .yellow: .softYellow
        case .teal: .softTeal
        case .brown: .softBrown
        }
    }

    /// Başka Desk'in kullanmadığı ilk renk.
    static func unused(by desks: [Desk]) -> DeskTint {
        let used = Set(desks.compactMap { $0.colorName.flatMap(DeskTint.init) })
        return allCases.first { !used.contains($0) } ?? .orange
    }
}

extension Desk {
    var tint: DeskTint { colorName.flatMap(DeskTint.init) ?? .orange }
}
