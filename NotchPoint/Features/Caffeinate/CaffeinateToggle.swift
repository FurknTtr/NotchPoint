//
//  CaffeinateToggle.swift
//  NotchPoint
//

import SwiftUI

/// Açık panelin sağ üstünde, Ayarlar dişlisinin yanındaki Caffeinate anahtarı.
/// Ayarlar › Genel'den tamamen gizlenebilir.
struct CaffeinateToggle: View {
    private let caffeinate = Caffeinate.shared

    var body: some View {
        Toggle(isOn: Binding(get: { caffeinate.isOn }, set: { caffeinate.setOn($0) })) {
            Image(systemName: caffeinate.isOn ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(caffeinate.isOn ? 0.9 : 0.6))
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .fixedSize()
        .help(caffeinate.isOn ? "Caffeinate açık: Mac ve ekran uyumuyor" : "Caffeinate: Mac'i uyanık tut")
    }
}
