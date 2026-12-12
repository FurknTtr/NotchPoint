//
//  PlaceholderTabView.swift
//  NotchPoint
//

import SwiftUI

/// Henüz uygulanmamış sekmeler için geçici içerik.
struct PlaceholderTabView: View {
    let title: String
    let symbol: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .light))
            Text(title)
                .font(.headline)
            Text(loc("Yakında"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.white.opacity(0.8))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
