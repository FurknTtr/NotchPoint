//
//  FilterBubble.swift
//  NotchPoint
//

import SwiftUI

/// Filtre baloncuğu (AI kartları, pano). Seçilince çevresinde kendi renginde halka yanar.
struct FilterBubble<Content: View>: View {
    let title: String
    let tint: Color
    let isActive: Bool
    /// Filtrenin gizlediği, ilgi bekleyen bir şey var: köşede beyaz *.
    var hasMark = false
    var size: CGFloat = 30
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button { withAnimation(.snappy) { action() } } label: {
            BubbleFace(tint: tint, isActive: isActive, hasMark: hasMark, size: size) { content }
        }
        .buttonStyle(.plain)
        .help(title)
    }
}

/// Baloncuğun görünüşü: yuvarlak içerik ve seçiliyken yanan halka. Basınca ne olacağını kullanan yer bağlar
/// (Dosyalar'daki baloncuklar sürüklenebildiği için düğme değil).
struct BubbleFace<Content: View>: View {
    let tint: Color
    let isActive: Bool
    var hasMark = false
    var size: CGFloat = 30
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(width: size, height: size)
            .clipShape(Circle())
            // Halkanın yeri hep ayrılı, seçilince simge oynamaz.
            .scaleEffect(0.76)
            .overlay { Circle().strokeBorder(tint, lineWidth: size > 25 ? 2 : 1.5).opacity(isActive ? 1 : 0) }
            .overlay(alignment: .topTrailing) {
                if hasMark {
                    Image(systemName: "asterisk")
                        .font(.system(size: 7, weight: .heavy))
                        .foregroundStyle(.white)
                        // Panelin siyahıyla boşluk: Gemini'nin beyaz simgesinde de okunsun.
                        .background(Circle().fill(.black).frame(width: 10, height: 10))
                        // Halkanın yeri boşken uzakta kalmasın, baloncuğun kenarına otursun.
                        .offset(x: -2, y: 2)
                }
            }
            .contentShape(Circle())
    }
}

/// Baloncuğun sistem simgeli içi.
struct FilterBubbleSymbol: View {
    let symbol: String
    let tint: Color
    let isActive: Bool
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.43, weight: .bold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(isActive ? 0.4 : 0.22))
    }
}
