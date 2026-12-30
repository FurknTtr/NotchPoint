//
//  TeamView.swift
//  NotchPoint
//

import SwiftUI

/// Ekip: solda üst ajanın kartı, sağda ona bağlı olanlar (üstte amblemler, altında üç satır), arada dallar. İki taraf aynı
/// ve sabit boyda; bağlı sayısı boyu değiştirmez.
struct TeamView: View {
    let group: ThreadGroup
    let onRemove: (AgentThread.ID) -> Void

    @Environment(CardBoard.self) private var board
    @Environment(RowSwipeTracker<AgentThread.ID>.self) private var swipe
    /// Amblemine basılan, üçüncü satıra gelen sohbet.
    @State private var picked: AgentThread.ID?

    private static let rowHeight: CGFloat = 38
    private static let spacing: CGFloat = 6
    private static let header: CGFloat = 34
    private static let branchWidth: CGFloat = 26
    static let rowCount = 3
    static let height = header + CGFloat(rowCount) * rowHeight + CGFloat(rowCount - 1) * spacing

    private var rows: [AgentThread] {
        let first = Array(group.members.prefix(Self.rowCount))
        guard let picked = group.members.first(where: { $0.id == picked }), !first.contains(where: { $0.id == picked.id })
        else { return first }
        return first.dropLast() + [picked]
    }

    private static func rowCenter(_ index: Int) -> CGFloat {
        header + CGFloat(index) * (rowHeight + spacing) + rowHeight / 2
    }

    var body: some View {
        VStack(spacing: Self.spacing) {
            GeometryReader { area in
                let left = (area.size.width * 0.34).rounded()
                HStack(spacing: 0) {
                    LeadCard(thread: group.lead)
                        .cardSwipe(group.lead.id, tracker: swipe) { onRemove(group.lead.id) }
                        .cardDrag(group.lead.id, board: board)
                        .frame(width: left)
                    branches
                        .frame(width: Self.branchWidth)
                    members(width: area.size.width - left - Self.branchWidth)
                }
            }
            .frame(height: Self.height)
            PinLimitAsk(threads: group.threads)
        }
        // Yeni bir izin gelince ilk üç sıra yine bekleyenlerin.
        .onChange(of: group.members.filter(\.isWaiting).map(\.id)) { picked = nil }
    }

    private func members(width: CGFloat) -> some View {
        VStack(spacing: Self.spacing) {
            HStack(spacing: 8) {
                AgentEmblems(threads: group.members, width: width - 110, picked: picked) { id in
                    withAnimation(.snappy) { picked = id }
                }
                Spacer(minLength: 0)
                Text(summary)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize()
            }
            .frame(height: Self.header - Self.spacing, alignment: .top)
            // Amblemin ipucu satırların üstüne taşar.
            .zIndex(1)
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, thread in
                ThreadRow(thread: thread, place: .member)
                    .cardSwipe(thread.id, tracker: swipe) { onRemove(thread.id) }
                    .cardDrag(thread.id, board: board)
                    .zIndex(Double(-index))
            }
        }
        .frame(width: width, height: Self.height, alignment: .top)
    }

    /// "2 izin, 6 bağlı"; aralarında soru da varsa "2 bekleyen".
    private var summary: String {
        let waiting = group.members.filter(\.isWaiting)
        let count = group.members.count
        if waiting.isEmpty { return loc("\(count) bağlı") }
        let hasQuestion = waiting.contains { $0.steps.first?.questions.isEmpty == false }
        return hasQuestion ? loc("\(waiting.count) bekleyen, \(count) bağlı") : loc("\(waiting.count) izin, \(count) bağlı")
    }

    /// Bekleyenin dalı ajanının renginde ve grilerin üstünde.
    private var branches: some View {
        ZStack {
            let rows = Array(rows.enumerated())
            ForEach(rows.filter { !$0.element.isWaiting }, id: \.element.id) { index, _ in
                Branch(target: Self.rowCenter(index)).stroke(.white.opacity(0.35), lineWidth: 1.5)
            }
            ForEach(rows.filter(\.element.isWaiting), id: \.element.id) { index, thread in
                Branch(target: Self.rowCenter(index)).stroke(thread.agent.glowColor, lineWidth: 2)
            }
        }
    }
}

/// Sol kartın ortasından `target` yüksekliğindeki satıra giden, köşeleri yuvarlak dal.
private struct Branch: Shape {
    let target: CGFloat

    func path(in rect: CGRect) -> Path {
        let end = CGPoint(x: rect.maxX, y: rect.minY + target)
        let radius = min(9, abs(end.y - rect.midY) / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addArc(tangent1End: CGPoint(x: rect.midX, y: rect.midY), tangent2End: CGPoint(x: rect.midX, y: end.y), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.midX, y: end.y), tangent2End: end, radius: radius)
        path.addLine(to: end)
        return path
    }
}
