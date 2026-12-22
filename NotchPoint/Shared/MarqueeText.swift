//
//  MarqueeText.swift
//  NotchPoint
//

import SwiftUI

/// Tek satırlık yazı; sığmıyorsa sonu "…" yerine silikleşir ve kayarak bütünü gösterilir. Sığıyorsa düz `Text` gibidir.
///
/// Sürekli dönmez: yazı göründüğünde ve değiştiğinde bir kez sona kadar kayıp başa döner, imleç üstündeyken tekrar tekrar
/// kayar. Kısa süreli olduğu için SwiftUI animasyonu yeterli (sürekli animasyonlar Core Animation ile, bkz. `PlayingBars`).
/// "Hareketi azalt" açıkken kendiliğinden kaymaz, sadece imleçle.
struct MarqueeText: View {
    let text: String
    let font: Font

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var visibleWidth: CGFloat = 0
    @State private var offset: CGFloat = 0
    @State private var isHovered = false
    @State private var scrollTask: Task<Void, Never>?

    /// Saniyede kayılan nokta ve uçlarda beklenen süre.
    private let speed: CGFloat = 30
    private let pause: Duration = .seconds(1.2)
    private let fadeWidth: CGFloat = 12

    init(_ text: String, font: Font) {
        self.text = text
        self.font = font
    }

    private var overflow: CGFloat { max(0, textWidth - visibleWidth) }

    var body: some View {
        // Görünmeyen kopya yeri belirler: sığarsa yazının kendi eni, sığmazsa verilen en.
        Text(text)
            .font(font)
            .lineLimit(1)
            .hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { visibleWidth = $0 }
            .overlay(alignment: .leading) {
                Text(text)
                    .font(font)
                    .lineLimit(1)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
                    .offset(x: offset)
            }
            .clipped()
            .mask { if overflow > 0 { edgeFade } else { Rectangle() } }
            .onHover { hovering in
                isHovered = hovering
                if hovering { scroll(repeating: true, after: .milliseconds(300)) } else { returnToStart() }
            }
            .onAppear { scrollOnce() }
            .onChange(of: text) {
                scrollTask?.cancel()
                offset = 0
                scrollOnce()
            }
            .onDisappear { scrollTask?.cancel() }
    }

    /// Kaymışken baş tarafı, baştayken son tarafı silikleşir.
    private var edgeFade: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: offset < 0 ? fadeWidth : 0)
            Rectangle()
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: offset > -overflow + 1 ? fadeWidth : 0)
        }
    }

    private func scrollOnce() {
        guard !reduceMotion else { return }
        scroll(repeating: false, after: pause)
    }

    private func scroll(repeating: Bool, after delay: Duration) {
        scrollTask?.cancel()
        scrollTask = Task {
            try? await Task.sleep(for: delay)
            repeat {
                // Ölçü ilk karede gelir; sığıyorsa hiçbir şey yapılmaz.
                guard !Task.isCancelled, overflow > 0 else { return }
                let distance = overflow + fadeWidth
                let duration = Double(distance / speed)
                withAnimation(.linear(duration: duration)) { offset = -distance }
                try? await Task.sleep(for: .seconds(duration) + pause)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.5)) { offset = 0 }
                try? await Task.sleep(for: .seconds(0.5) + pause)
            } while repeating && isHovered && !Task.isCancelled
        }
    }

    private func returnToStart() {
        scrollTask?.cancel()
        guard offset != 0 else { return }
        withAnimation(.easeInOut(duration: 0.4)) { offset = 0 }
    }
}
