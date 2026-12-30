//
//  TeamView.swift
//  NotchPoint
//

import SwiftUI

/// Ekip: solda üst ajanın kartı, sağda doğrudan bağlıları (üstte amblemler, altında kendi içinde kayan satırlar), arada
/// dallar. İki taraf aynı ve sabit boyda; bağlı sayısı boyu değiştirmez. Bir worker'ın alt ekibinden ikisi
/// altında durur (`Subteam`); "+3 Agent" ile o worker sola geçer, bütün alt ekibi sağda durur.
struct TeamView: View {
    let group: ThreadGroup
    let onRemove: (AgentThread.ID) -> Void

    @Environment(CardBoard.self) private var board
    @Environment(RowSwipeTracker<AgentThread.ID>.self) private var swipe
    @State private var scroll = MemberScroll()

    private static let branchWidth: CGFloat = 26

    /// Alt ekibi gösterilen worker; kartı ya da ekibi kalktıysa üst ajana dönülür.
    private var focus: AgentThread? {
        group.members.first { $0.id == board.focus && !group.subteam(of: $0.id).isEmpty }
    }

    var body: some View {
        let focus = focus
        let items = group.items(focus: focus?.id)
        let rows = MemberRows(items)
        VStack(spacing: 6) {
            GeometryReader { area in
                let left = (area.size.width * 0.34).rounded()
                let lead = focus ?? group.lead
                HStack(spacing: 0) {
                    LeadCard(thread: lead)
                        .cardSwipe(lead.id, tracker: swipe) { onRemove(lead.id) }
                        .cardDrag(lead.id, board: board)
                        .id(lead.id)
                        .frame(width: left)
                    Branches(rows: rows, scroll: scroll)
                        .frame(width: Self.branchWidth)
                    members(rows, focus: focus, width: area.size.width - left - Self.branchWidth)
                }
            }
            .frame(height: MemberRows.height)
            PinLimitAsk(threads: group.threads)
        }
        // Alt ekipte görünmeyen yeni sohbet, bütün ekip ekranı açılana kadar görülmüş sayılmaz.
        .onChange(of: items.map(\.thread.linkKey), initial: true) { _, keys in AgentLinks.shared.markSeen(keys) }
    }

    private func members(_ rows: MemberRows, focus: AgentThread?, width: CGFloat) -> some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                header(focus: focus, width: width, proxy: proxy)
                    .frame(height: MemberRows.header, alignment: .top)
                    // Amblemin ipucu satırların üstüne taşar.
                    .zIndex(1)
                if rows.scrolls {
                    ScrollView { list(rows, width: width) }
                        .scrollIndicators(.never)
                        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { scroll.offset = $1 }
                        // Yeni bir izin en üste gelir; liste aşağıdaysa görünmezdi.
                        .onChange(of: group.members.filter(\.isWaiting).map(\.id)) { old, new in
                            guard let first = rows.items.first, !Set(new).isSubset(of: old) else { return }
                            withAnimation(.snappy) { proxy.scrollTo(first.id, anchor: .top) }
                        }
                        // Worker sola geçince ve geri dönünce liste baştan başlar.
                        .id(focus?.id)
                        .onDisappear { if !rows.scrolls { scroll.offset = 0 } }
                } else {
                    list(rows, width: width)
                }
            }
            .frame(width: width, height: MemberRows.height, alignment: .top)
        }
        .onChange(of: focus?.id) { scroll.offset = 0 }
    }

    @ViewBuilder
    private func header(focus: AgentThread?, width: CGFloat, proxy: ScrollViewProxy) -> some View {
        if let focus {
            let team = group.subteam(of: focus.id)
            let elsewhere = group.threads.filter { thread in thread.id != focus.id && !team.contains { $0.id == thread.id } }
            SubteamPath(lead: group.lead, worker: focus, summary: summary(of: team, count: loc("\(team.count) worker")),
                        waitingElsewhere: elsewhere.map(\.steps.count).reduce(0, +))
        } else {
            let direct = group.direct
            HStack(spacing: 8) {
                AgentEmblems(threads: direct, waiting: Set(direct.filter { group.firstWaiting(under: $0) != nil }.map(\.id)),
                             width: width - 110) { id in
                    withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) }
                } onMore: { id in
                    withAnimation(.snappy) { proxy.scrollTo(id, anchor: .top) }
                }
                Spacer(minLength: 0)
                Text(summary(of: group.members, count: loc("\(direct.count) bağlı")))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize()
            }
        }
    }

    private func list(_ rows: MemberRows, width: CGFloat) -> some View {
        VStack(spacing: rows.spacing) {
            ForEach(Array(rows.items.enumerated()), id: \.element.id) { index, item in
                Group {
                    switch item.kind {
                    case .row:
                        ThreadRow(thread: item.thread, place: .member, isWide: width > 420, padding: (rows.rowHeight - 26) / 2,
                                  isNested: item.isNested, showsOpener: item.showsOpener)
                            .cardSwipe(item.thread.id, tracker: swipe, slidesIn: !item.isNested) { onRemove(item.thread.id) }
                            .cardDrag(item.thread.id, board: board)
                    case .more(let hidden, let waiting):
                        SubteamMoreRow(worker: item.thread, hidden: hidden, waiting: waiting)
                            .frame(height: Subteam.moreHeight)
                    }
                }
                .padding(.leading, item.isNested ? Subteam.indent : 0)
                .overlay(alignment: .topLeading) {
                    let targets = rows.subteamTargets(of: index)
                    if !targets.isEmpty { SubteamBranches(targets: targets).offset(y: rows.rowHeight) }
                }
                .zIndex(Double(-index))
            }
        }
    }

    /// "2 izin, 6 bağlı"; aralarında soru da varsa "2 bekleyen". Bekleyenler bütün katlardan.
    private func summary(of threads: [AgentThread], count: String) -> String {
        let waiting = threads.filter(\.isWaiting)
        if waiting.isEmpty { return count }
        let hasQuestion = waiting.contains { $0.steps.first?.questions.isEmpty == false }
        return (hasQuestion ? loc("\(waiting.count) bekleyen") : loc("\(waiting.count) izin")) + ", " + count
    }
}

/// Sağ taraftaki satırların ölçüleri. Sığıyorsa rahat; sığmıyorsa satırlar biraz sıkışır, sonrakinin ucu görünür ve devamı
/// olduğu anlaşılır.
private struct MemberRows {
    static let height: CGFloat = 160
    static let header: CGFloat = 34

    let items: [TeamItem]
    private let isTight: Bool
    let scrolls: Bool

    var rowHeight: CGFloat { isTight ? 35 : 38 }
    var spacing: CGFloat { isTight ? 4 : 6 }

    init(_ items: [TeamItem]) {
        self.items = items
        func total(row: CGFloat, spacing: CGFloat) -> CGFloat {
            items.map { Self.height(of: $0, row: row) }.reduce(0, +) + CGFloat(max(0, items.count - 1)) * spacing
        }
        isTight = total(row: 38, spacing: 6) > Self.height - Self.header
        scrolls = total(row: 35, spacing: 4) > Self.height - Self.header
    }

    private static func height(of item: TeamItem, row: CGFloat) -> CGFloat {
        if case .more = item.kind { return Subteam.moreHeight }
        return row
    }

    /// `index`'teki satırın altındaki alt ekip satırlarının ortası, o satırın altından ölçülür.
    func subteamTargets(of index: Int) -> [(id: String, center: CGFloat, waiting: AgentThread?)] {
        guard !items[index].isNested else { return [] }
        var top: CGFloat = 0
        return items[(index + 1)...].prefix(while: \.isNested).map { item in
            top += spacing
            let height = Self.height(of: item, row: rowHeight)
            defer { top += height }
            var waiting: AgentThread?
            if case .row = item.kind, item.thread.isWaiting { waiting = item.thread }
            return (item.id, top + height / 2, waiting)
        }
    }

    /// Dal giden satırlar (alt ekip satırları sahibinin satırından çıkan dallara bağlı): ortası ve ne kadarının göründüğü (0–1).
    func branches(offset: CGFloat) -> [(thread: AgentThread, center: CGFloat, visible: CGFloat)] {
        var top = Self.header - offset
        return items.compactMap { item in
            let height = Self.height(of: item, row: rowHeight)
            defer { top += height + spacing }
            if item.isNested { return nil }
            let shown = min(top + height, Self.height) - max(top, Self.header)
            return (item.thread, top + height / 2, max(0, shown) / height)
        }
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
    let rows: MemberRows
    let scroll: MemberScroll

    var body: some View {
        ZStack {
            ForEach(rows.branches(offset: rows.scrolls ? scroll.offset : 0), id: \.thread.id) { thread, center, visible in
                if visible > 0.5 {
                    Branch(target: center)
                        .branchPen(waiting: thread.isWaiting ? thread : nil)
                        .opacity(min(1, (visible - 0.5) * 4))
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
        let radius = min(BranchPen.radius, abs(end.y - rect.midY) / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addArc(tangent1End: CGPoint(x: rect.midX, y: rect.midY), tangent2End: CGPoint(x: rect.midX, y: end.y), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.midX, y: end.y), tangent2End: end, radius: radius)
        path.addLine(to: end)
        return path
    }
}
