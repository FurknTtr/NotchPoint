//
//  NewTag.swift
//  NotchPoint
//

import SwiftUI

extension Color {
    /// "Yeni" etiketi ve amblem çerçevesi; "Bitti" tikinin yeşilinden ayrı.
    static let newcomer = Color(red: 0x5D / 255, green: 0xCA / 255, blue: 0xA5 / 255)
    static let onNewcomer = Color(red: 0x04 / 255, green: 0x34 / 255, blue: 0x2C / 255)
}

/// Ekibe kendiliğinden yeni bağlanan sohbetin adının yanında; görülüp panel kapanınca kalkar (`AgentLinks`).
struct NewTag: View {
    var body: some View {
        Text(loc("Yeni"))
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(Color.onNewcomer)
            .fixedSize()
            .padding(.horizontal, 5)
            .frame(height: 13)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.newcomer))
            .allowsHitTesting(false)
    }
}
