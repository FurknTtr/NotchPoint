//
//  QuickHint.swift
//  NotchPoint
//

import SwiftUI

extension View {
    /// İmleç üstünde kısa bir an bekleyince altında beliren yazı. Sistemin ipucu (`.help`) ~1–2 sn sonra çıkıyor.
    /// - Parameters:
    ///   - alignment: Yazı simgeye ortalı mı, panelin sağ kenarına yakınsa sağa yaslı mı duracak.
    ///   - isForced: İmleç beklemeden hemen göster (ör. üstüne dosya getirilince).
    ///   - isAbove: Altta yer yoksa üstte çıksın (`maxWidth` verilmişse geçmez).
    ///   - maxWidth: Uzun yazı bu enden sonra alt satıra iner; verilmezse hep tek satır.
    func quickHint(
        _ text: String, isEnabled: Bool = true, isForced: Bool = false, alignment: HorizontalAlignment = .center,
        isAbove: Bool = false, maxWidth: CGFloat? = nil
    ) -> some View {
        modifier(QuickHint(text: text, isEnabled: isEnabled, isForced: isForced, alignment: alignment, isAbove: isAbove, maxWidth: maxWidth))
    }
}

struct QuickHint: ViewModifier {
    let text: String
    let isEnabled: Bool
    let isForced: Bool
    let alignment: HorizontalAlignment
    let isAbove: Bool
    let maxWidth: CGFloat?

    private static let delay: Duration = .milliseconds(300)
    nonisolated private static let height: CGFloat = 19
    /// Tek satırlık ipucunun simgenin kenarından ne kadar taştığı.
    nonisolated static let reach = height + 4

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
            .overlay(alignment: Alignment(horizontal: alignment, vertical: isAbove ? .top : .bottom)) {
                if isShown || isForced, isEnabled, let maxWidth {
                    WrappedWidth(max: maxWidth) {
                        Text(text)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.leading)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: Self.height / 2).fill(Color(white: 0.2)))
                    .fixedSize()
                    // Kaç satır olursa olsun simgenin hemen altından başlar.
                    .frame(height: 0, alignment: .top)
                    .offset(y: 4)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                } else if isShown || isForced, isEnabled {
                    Text(text)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white)
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .frame(height: Self.height)
                        .background(Capsule().fill(Color(white: 0.2)))
                        // Simgenin hemen altına ya da üstüne.
                        .offset(y: isAbove ? -Self.reach : Self.reach)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
            .animation(.easeOut(duration: 0.12), value: isShown)
    }
}

/// Yazı kısaysa kendi eninde, uzunsa `max` eninde ve gereken kadar satır.
private struct WrappedWidth: Layout {
    let max: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        let ideal = text.sizeThatFits(.unspecified)
        return ideal.width <= max ? ideal : text.sizeThatFits(ProposedViewSize(width: max, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
