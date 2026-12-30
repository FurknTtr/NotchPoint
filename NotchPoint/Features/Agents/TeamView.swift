//
//  TeamView.swift
//  NotchPoint
//

import SwiftUI

/// Ekip: solda üst ajanın kartı, sağda ona bağlı olanlar (üstte amblemler, altında kendi içinde kayan satırlar), arada
/// dallar. İki taraf aynı ve sabit boyda; bağlı sayısı boyu değiştirmez.
struct TeamView: View {
    let group: ThreadGroup
    let onRemove: (AgentThread.ID) -> Void

    @Environment(CardBoard.self) private var board
    @Environment(RowSwipeTracker<AgentThread.ID>.self) private var swipe
    @State private var scroll = MemberScroll()

    private static let branchWidth: CGFloat = 26

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { area in
                let left = (area.size.width * 0.34).rounded()
                HStack(spacing: 0) {
                    LeadCard(thread: group.lead)
                        .cardSwipe(group.lead.id, tracker: swipe) { onRemove(group.lead.id) }
                        .cardDrag(group.lead.id, board: board)
                        .frame(width: left)
                    Branches(members: group.members, rows: rows, scroll: scroll)
                        .frame(width: Self.branchWidth)
                    members(width: area.size.width - left - Self.branchWidth)
                }
            }
            .frame(height: MemberRows.height)
            PinLimitAsk(threads: group.threads)
        }
        .onChange(of: group.members.map(\.linkKey), initial: true) { _, keys in AgentLinks.shared.markSeen(keys) }
    }

    private var rows: MemberRows { MemberRows(count: group.members.count) }

    private func members(width: CGFloat) -> some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    AgentEmblems(threads: group.members, width: width - 110) { id in
                        withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) }
                    } onMore: { id in
                        withAnimation(.snappy) { proxy.scrollTo(id, anchor: .top) }
                    }
                    Spacer(minLength: 0)
                    Text(summary)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                        .fixedSize()
                }
                .frame(height: MemberRows.header, alignment: .top)
                // Amblemin ipucu satırların üstüne taşar.
                .zIndex(1)
                if rows.scrolls {
                    ScrollView { list(width: width) }
                        .scrollIndicators(.never)
                        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { scroll.offset = $1 }
                        // Yeni bir izin en üste gelir; liste aşağıdaysa görünmezdi.
                        .onChange(of: group.members.filter(\.isWaiting).map(\.id)) { old, new in
                            guard let first = new.first, !Set(new).isSubset(of: old) else { return }
                            withAnimation(.snappy) { proxy.scrollTo(first, anchor: .top) }
                        }
                        .onDisappear { scroll.offset = 0 }
                } else {
                    list(width: width)
                }
            }
            .frame(width: width, height: MemberRows.height, alignment: .top)
        }
    }

    private func list(width: CGFloat) -> some View {
        VStack(spacing: rows.spacing) {
            ForEach(Array(group.members.enumerated()), id: \.element.id) { index, thread in
                ThreadRow(thread: thread, place: .member, isWide: width > 420, padding: (rows.rowHeight - 26) / 2)
                    .cardSwipe(thread.id, tracker: swipe) { onRemove(thread.id) }
                    .cardDrag(thread.id, board: board)
                    .zIndex(Double(-index))
            }
        }
    }

    /// "2 izin, 6 bağlı"; aralarında soru da varsa "2 bekleyen".
    private var summary: String {
        let waiting = group.members.filter(\.isWaiting)
        let count = group.members.count
        if waiting.isEmpty { return loc("\(count) bağlı") }
        let hasQuestion = waiting.contains { $0.steps.first?.questions.isEmpty == false }
        return hasQuestion ? loc("\(waiting.count) bekleyen, \(count) bağlı") : loc("\(waiting.count) izin, \(count) bağlı")
    }
}

/// Sağ taraftaki satırların ölçüleri. Üçe kadar tam sığar; fazlasında satırlar biraz sıkışır, dördüncünün ucu görünür ve
/// devamı olduğu anlaşılır.
private struct MemberRows {
    static let height: CGFloat = 160
    static let header: CGFloat = 34

    let count: Int

    var scrolls: Bool { count > 3 }
    var rowHeight: CGFloat { scrolls ? 35 : 38 }
    var spacing: CGFloat { scrolls ? 4 : 6 }

    /// Satırın ortası ve ne kadarının göründüğü (0–1).
    func place(of index: Int, offset: CGFloat) -> (center: CGFloat, visible: CGFloat) {
        let top = Self.header + CGFloat(index) * (rowHeight + spacing) - offset
        let shown = min(top + rowHeight, Self.height) - max(top, Self.header)
        return (top + rowHeight / 2, max(0, shown) / rowHeight)
    }
}

/// Listenin kaydığı yer. Ayrı durur: kayarken satırlar değil sadece dallar yeniden çizilsin.
@Observable
private final class MemberScroll {
    var offset: CGFloat = 0
}

/// Sol kartın ortasından görünen satırlara giden dallar; liste kayınca satırla birlikte hareket eder, satır yarıya kadar
/// gizlenince solar. Bekleyenin dalı ajanının renginde ve grilerin üstünde.
private struct Branches: View {
    let members: [AgentThread]
    let rows: MemberRows
    let scroll: MemberScroll

    var body: some View {
        ZStack {
            ForEach(Array(members.enumerated()), id: \.element.id) { index, thread in
                let place = rows.place(of: index, offset: rows.scrolls ? scroll.offset : 0)
                if place.visible > 0.5 {
                    Branch(target: place.center)
                        .stroke(thread.isWaiting ? thread.agent.glowColor : .white.opacity(0.35), lineWidth: thread.isWaiting ? 2 : 1.5)
                        .opacity(min(1, (place.visible - 0.5) * 4))
                        .zIndex(thread.isWaiting ? 1 : 0)
                }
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
