//
//  RowControls.swift
//  NotchPoint
//

import SwiftUI

/// Satırdaki yazılı düğme (İzin ver, Aç, Kaldır…): imleç gelince parlar, basınca küçülür. Yazı hiç bölünmez.
struct RowButtonStyle: ButtonStyle {
    /// Öne çıkan düğmenin dolgusu (ajanın rengi); `nil`: gri.
    var tint: Color?
    /// Dar yerde yanlardaki boşluk azalır.
    var isTight = false
    /// Yanları tam yuvarlak; yuvarlak köşeli kutunun içinde.
    var isPill = false

    func makeBody(configuration: Configuration) -> some View {
        Face(tint: tint, isTight: isTight, isPill: isPill, isPressed: configuration.isPressed) { configuration.label }
    }

    private struct Face<Label: View>: View {
        let tint: Color?
        let isTight: Bool
        let isPill: Bool
        let isPressed: Bool
        @ViewBuilder let label: Label
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            label
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(tint?.readableForeground ?? .white.opacity(0.9))
                .padding(.horizontal, isTight ? 6 : 10)
                .frame(height: 24)
                .background {
                    RoundedRectangle(cornerRadius: isPill ? 12 : 7)
                        .fill(tint ?? .white.opacity(isHovered ? 0.26 : 0.15))
                        .brightness(tint != nil && isHovered ? 0.1 : 0)
                }
                .contentShape(Rectangle())
                .scaleEffect(isPressed ? 0.95 : 1)
                .opacity(isEnabled ? (isPressed ? 0.75 : 1) : 0.45)
                .onHover { isHovered = $0 }
                .animation(.easeOut(duration: 0.12), value: isHovered)
        }
    }
}

/// Yazısız küçük düğme (⋯, kapat, geri).
struct RowGlyphButton: View {
    let symbol: String
    let title: String
    var size: CGFloat = 12
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
        }
        .buttonStyle(Style())
        .accessibilityLabel(title)
    }

    private struct Style: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            Face(isPressed: configuration.isPressed) { configuration.label }
        }
    }

    private struct Face<Label: View>: View {
        let isPressed: Bool
        @ViewBuilder let label: Label
        @State private var isHovered = false

        var body: some View {
            label
                .foregroundStyle(.white.opacity(isHovered ? 1 : 0.5))
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(isPressed ? 0.25 : isHovered ? 0.12 : 0)))
                .contentShape(Rectangle())
                .onHover { isHovered = $0 }
        }
    }
}

/// Satırın zemini: üstündeki düğmelerin dışında kalan her yeri basılır.
struct RowBackgroundStyle: ButtonStyle {
    /// Bekleyen sohbetin çerçevesi.
    let border: Color?
    /// İmleç satırın herhangi bir yerinde.
    let isHovered: Bool

    func makeBody(configuration: Configuration) -> some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(.white.opacity(configuration.isPressed ? 0.18 : isHovered ? 0.12 : 0.07))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(border ?? .clear))
            .contentShape(RoundedRectangle(cornerRadius: 10))
            .animation(.easeOut(duration: 0.12), value: isHovered)
    }
}

/// İçindeki yazı kadar yer kaplar, `width`'i geçmez. (`frame(maxWidth:)` kısa yazıda da o eni tutuyor.)
struct CappedWidth: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let ideal = content.sizeThatFits(.unspecified)
        return CGSize(width: min(ideal.width, width, proposal.width ?? .infinity), height: ideal.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Yan yana dizer, sığmayanı alt satıra indirir.
struct WrappingRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(in: proposal.width ?? .infinity, subviews)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(in: bounds.width, subviews)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .unspecified)
        }
    }

    private func frames(in width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        var origin = CGPoint.zero, rowHeight: CGFloat = 0
        return subviews.map { view in
            let size = view.sizeThatFits(.unspecified)
            // Ölçüyle yerleştirme arasındaki yuvarlama farkı satır kırmasın.
            if origin.x > 0, origin.x + size.width > width + 0.5 {
                origin = CGPoint(x: 0, y: origin.y + rowHeight + spacing)
                rowHeight = 0
            }
            defer { origin.x += size.width + spacing }
            rowHeight = max(rowHeight, size.height)
            return CGRect(origin: origin, size: size)
        }
    }
}
