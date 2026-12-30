//
//  AgentCards.swift
//  NotchPoint
//

import SwiftUI

/// Kartın solundaki simge: ajanı taşıyan uygulamanın simgesi (Gemini, Claude, ChatGPT), sağ alt köşesinde durum
/// rozeti (el = onay bekliyor, tik = bitti). Uygulama bulunamazsa sadece rozet simgesi büyük gösterilir.
struct AgentBadgeIcon: View {
    let agent: CodingAgent
    let symbol: String
    let tint: Color
    /// Simgenin çerçevesi; durum rozetinin altında kalır, onu kesmez.
    var ring: Color = .clear
    /// Biten sohbette simge ve rozet soluklaşır, çerçeve değil.
    var dimming: Double = 1

    private var appIcon: NSImage? {
        AgentDetector.shared.found.first { $0.agent == agent }?.apps.first?.icon
    }

    var body: some View {
        if let appIcon {
            Image(nsImage: appIcon)
                .resizable()
                .frame(width: 26, height: 26)
                .opacity(dimming)
                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(ring, lineWidth: 2) }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: symbol)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 14, height: 14)
                        .background(Circle().fill(tint))
                        .overlay(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 1.5))
                        .opacity(dimming)
                        .offset(x: 4, y: 3)
                }
        } else {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(tint)
                .opacity(dimming)
                .frame(width: 26, height: 26)
                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(ring, lineWidth: 2) }
        }
    }
}
