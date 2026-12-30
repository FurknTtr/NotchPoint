//
//  AgentEmblems.swift
//  NotchPoint
//

import SwiftUI

/// Ekipteki ajanların üst üste binen amblemleri, köşelerinde durumları. Sığmayanların sayısı sondaki yuvarlakta yazar;
/// bekleyenler başta olduğu için hep görünür.
struct AgentEmblems: View {
    let threads: [AgentThread]
    /// Kendisi ya da alt ekibinden biri bekleyenler: el gösterir.
    let waiting: Set<AgentThread.ID>
    let width: CGFloat
    let onPick: (AgentThread.ID) -> Void
    /// Sayıya basınca: amblemi sığmayan ilk sohbet.
    let onMore: (AgentThread.ID) -> Void

    @Environment(CardBoard.self) private var board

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
                Button("+\(threads.count - shownCount)") { onMore(threads[shownCount].id) }
                    // Üstüne gelinen satırın amblemi burada.
                    .buttonStyle(MoreStyle(size: Self.size, isLit: threads.dropFirst(shownCount).contains { $0.id == board.highlighted }))
                    .zIndex(-100)
            }
        }
    }

    private func emblem(_ thread: AgentThread) -> some View {
        let isLit = board.highlighted == thread.id
        let isWaiting = waiting.contains(thread.id)
        let badge = isWaiting ? AgentThread.waitingBadge : thread.badge
        return Button { onPick(thread.id) } label: {
            AgentBadgeIcon(agent: thread.agent, symbol: badge.symbol, tint: badge.tint,
                           ring: isLit ? .white.opacity(0.9) : AgentLinks.shared.isNew(thread.linkKey) ? .newcomer : .clear,
                           dimming: thread.phase == .finished && !isWaiting && !isLit ? 0.45 : 1)
        }
        .buttonStyle(EmblemStyle(isLit: isLit))
        .onHover { board.highlight(thread.id, $0) }
        .quickHint(thread.displayName, alignment: .leading)
        .accessibilityLabel(thread.displayName)
    }

    private struct EmblemStyle: ButtonStyle {
        let isLit: Bool

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .brightness(isLit ? 0.12 : 0)
                .scaleEffect(configuration.isPressed ? 0.92 : 1)
                .contentShape(Rectangle())
                .animation(.easeOut(duration: 0.12), value: isLit)
        }
    }

    private struct MoreStyle: ButtonStyle {
        let size: CGFloat
        let isLit: Bool

        func makeBody(configuration: Configuration) -> some View {
            Face(size: size, isLit: isLit, isPressed: configuration.isPressed) { configuration.label }
        }

        private struct Face<Label: View>: View {
            let size: CGFloat
            let isLit: Bool
            let isPressed: Bool
            @ViewBuilder let label: Label
            @State private var isHovered = false

            var body: some View {
                label
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(isHovered || isLit ? 1 : 0.8))
                    .frame(width: size, height: size)
                    .background(Circle().fill(Color(white: isHovered || isLit ? 0.36 : 0.2)))
                    .overlay(Circle().strokeBorder(.white, lineWidth: 1.5).opacity(isLit ? 0.9 : 0))
                    .scaleEffect(isPressed ? 0.92 : 1)
                    .contentShape(Circle())
                    .onHover { isHovered = $0 }
                    .animation(.easeOut(duration: 0.12), value: isHovered || isLit)
            }
        }
    }
}
