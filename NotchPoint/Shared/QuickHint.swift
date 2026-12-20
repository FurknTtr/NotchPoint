//
//  QuickHint.swift
//  NotchPoint
//

import SwiftUI

extension View {
    /// İmleç üstünde kısa bir an bekleyince altında beliren yazı. Sistemin ipucu (`.help`) ~1–2 sn sonra çıkıyor.
    /// - Parameter alignment: Yazı simgeye ortalı mı, panelin sağ kenarına yakınsa sağa yaslı mı duracak.
    func quickHint(_ text: String, isEnabled: Bool = true, alignment: HorizontalAlignment = .center) -> some View {
        modifier(QuickHint(text: text, isEnabled: isEnabled, alignment: alignment))
    }
}

private struct QuickHint: ViewModifier {
    let text: String
    let isEnabled: Bool
    let alignment: HorizontalAlignment

    private static let delay: Duration = .milliseconds(300)
    private static let height: CGFloat = 19

    @State private var isHovering = false
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .onHover { isHovering = $0 }
            // İmleç çıkınca iş iptal olur, yazı hemen kalkar.
            .task(id: isHovering) {
                guard isHovering else {
                    isShown = false
                    return
                }
                try? await Task.sleep(for: Self.delay)
                if !Task.isCancelled { isShown = true }
            }
            .overlay(alignment: Alignment(horizontal: alignment, vertical: .bottom)) {
                if isShown, isEnabled {
                    Text(text)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white)
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .frame(height: Self.height)
                        .background(Capsule().fill(Color(white: 0.2)))
                        // Simgenin hemen altına.
                        .offset(y: Self.height + 4)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
            .animation(.easeOut(duration: 0.12), value: isShown)
    }
}
