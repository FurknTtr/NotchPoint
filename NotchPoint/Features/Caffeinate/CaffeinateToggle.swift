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
    /// Sistemin ipucu (`.help`) ~1–2 sn sonra çıkıyordu, kullanıcıya çok uzun geldi.
    private static let hintDelay: Duration = .milliseconds(300)

    @State private var isHovering = false
    @State private var showsHint = false

    private var hint: String { caffeinate.isOn ? loc("Açık Tut: On") : loc("Açık Tut: Off") }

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
        .onHover { isHovering = $0 }
        // İmleç çıkınca iş iptal olur, yazı hemen kalkar.
        .task(id: isHovering) {
            guard isHovering else {
                showsHint = false
                return
            }
            try? await Task.sleep(for: Self.hintDelay)
            if !Task.isCancelled { showsHint = true }
        }
        .overlay(alignment: .top) {
            if showsHint {
                Text(hint)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white)
                    .fixedSize()
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color(white: 0.2)))
                    .offset(y: size + 4)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.12), value: showsHint)
    }
}
