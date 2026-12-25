//
//  CaffeinateToggle.swift
//  NotchPoint
//

import SwiftUI

/// Açık panelin sağ üstünde, Ayarlar dişlisinin yanındaki Caffeinate düğmesi: sadece simge,
/// basınca açılıp kapanır (açıkken fincan dolu). İmleç üstünde kısa bir an bekleyince altında
/// durum yazısı belirir. Ayarlar › Genel'den tamamen gizlenebilir.
struct CaffeinateToggle: View {
    private let caffeinate = Caffeinate.shared
    /// Dişliyle aynı boyut (`NotchSettingsButton`).
    private let size: CGFloat = 24

    private var hint: String { caffeinate.isOn ? loc("Caffeinate: Açık") : loc("Caffeinate: Kapalı") }

    var body: some View {
        Button {
            caffeinate.setOn(!caffeinate.isOn)
        } label: {
            Image(systemName: caffeinate.isOn ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(caffeinate.isOn ? 0.95 : 0.6))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hint)
        .quickHint(hint)
    }
}
