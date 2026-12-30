//
//  AgentEmblems.swift
//  NotchPoint
//

import SwiftUI

/// Ekipteki ajanların üst üste binen amblemleri, köşelerinde durumları. Sığmayanların sayısı sondaki yuvarlakta yazar;
/// bekleyenler başta olduğu için hep görünür.
struct AgentEmblems: View {
    let threads: [AgentThread]
    let width: CGFloat
    /// Üçüncü satıra getirilen sohbet.
    var picked: AgentThread.ID?
    /// `nil`: sadece gösterir.
    var onPick: ((AgentThread.ID) -> Void)?

    private static let size: CGFloat = 26
    private static let overlap: CGFloat = 3

    /// Yerin aldığı kadarı; hepsi sığmıyorsa bir yer sayıya ayrılır.
    private var shownCount: Int {
        let room = max(1, Int((width + Self.overlap) / (Self.size - Self.overlap)))
        return threads.count <= room ? threads.count : room - 1
    }

    var body: some View {
        HStack(spacing: -Self.overlap) {
            ForEach(Array(threads.prefix(shownCount).enumerated()), id: \.element.id) { index, thread in
                emblem(thread)
                    // Soldaki üstte: köşesindeki işaret yandakinin altında kalmasın.
                    .zIndex(Double(-index))
            }
            if threads.count > shownCount {
                Text(verbatim: "+\(threads.count - shownCount)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: Self.size, height: Self.size)
                    .background(Circle().fill(Color(white: 0.2)))
                    .zIndex(-100)
            }
        }
    }

    @ViewBuilder
    private func emblem(_ thread: AgentThread) -> some View {
        if let onPick {
            Button { onPick(thread.id) } label: { icon(thread) }
                .buttonStyle(EmblemStyle(isPicked: picked == thread.id))
                .quickHint(thread.displayName, alignment: .leading)
                .accessibilityLabel(thread.displayName)
        } else {
            icon(thread)
        }
    }

    private func icon(_ thread: AgentThread) -> some View {
        AgentBadgeIcon(agent: thread.agent, symbol: thread.badge.symbol, tint: thread.badge.tint)
            .opacity(thread.phase == .finished && !thread.isWaiting ? 0.45 : 1)
    }

    private struct EmblemStyle: ButtonStyle {
        let isPicked: Bool

        func makeBody(configuration: Configuration) -> some View {
            Face(isPicked: isPicked, isPressed: configuration.isPressed) { configuration.label }
        }

        private struct Face<Label: View>: View {
            let isPicked: Bool
            let isPressed: Bool
            @ViewBuilder let label: Label
            @State private var isHovered = false

            var body: some View {
                label
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white, lineWidth: 1.5).opacity(isPicked ? 0.9 : 0))
                    .brightness(isHovered ? 0.15 : 0)
                    .scaleEffect(isPressed ? 0.92 : 1)
                    .contentShape(Rectangle())
                    .onHover { isHovered = $0 }
                    .animation(.easeOut(duration: 0.12), value: isHovered)
            }
        }
    }
}
