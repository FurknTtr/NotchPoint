//
//  Subteam.swift
//  NotchPoint
//

import SwiftUI

/// Alt ekibin (worker'ın açtığı worker'lar) sayıları ve görünüşü; hepsi burada, kolay değişsin.
enum Subteam {
    /// Bir worker'ın altında her zaman görünen satır; gerisi "+3 Agent" düğmesinde.
    static let limit = 2
    /// Alt satırın girintisi, kaçıncı kat olursa olsun aynı.
    static let indent: CGFloat = 24
    /// Sahibinin satırının altından inen dalın soldan yeri; satırın köşe yuvarlağının bittiği nokta.
    static let branchX: CGFloat = 10
    static let moreHeight: CGFloat = 26
    static let animation = Animation.snappy
}

/// Ekibin sağındaki bir satır.
struct TeamItem: Identifiable {
    enum Kind {
        /// Bir sohbet.
        case row
        /// "+3 Agent": `thread`'in alt ekibinden görünmeyenler.
        case more(hidden: Int, waiting: Int)
    }

    let kind: Kind
    let thread: AgentThread
    /// Alt ekipten: girintili.
    let isNested: Bool
    /// Onu açan, hemen üstteki sahibi değil: adın altında kimin açtığı yazar.
    var showsOpener = false

    var id: String {
        if case .more = kind { return "more " + thread.id }
        return thread.id
    }
}

extension ThreadGroup {
    /// Bir sohbetin altındaki herkes, bütün katlar.
    func subteam(of id: AgentThread.ID) -> [AgentThread] {
        members.filter { member in
            var next = openers[member.id]
            while let opener = next, opener != lead.id {
                if opener == id { return true }
                next = openers[opener]
            }
            return false
        }
    }

    /// Sola geçip alt ekibi gösterilen worker; kartı ya da ekibi kalktıysa `nil`, üst ajana dönülür.
    func focused(_ id: AgentThread.ID?) -> AgentThread? {
        members.first { $0.id == id && !subteam(of: $0.id).isEmpty }
    }

    /// Üst ajanın doğrudan bağlıları; alt ekibinde bekleyen olan da bekleyen gibi üste çıkar.
    var direct: [AgentThread] {
        let direct = members.filter { openers[$0.id] == lead.id }
        let waiting = Dictionary(uniqueKeysWithValues: direct.map { ($0.id, firstWaiting(under: $0)) })
        return direct.sorted { $0.comes(before: $1) { waiting[$0.id] ?? nil } }
    }

    /// Kendisinin ya da alt ekibindeki birinin en eski isteği.
    func firstWaiting(under thread: AgentThread) -> Date? {
        ([thread] + subteam(of: thread.id)).compactMap { $0.steps.first?.date }.min()
    }

    /// Sağdaki satırlar. `focus`: sola geçip bütün alt ekibi gösterilen worker.
    func items(focus: AgentThread.ID?) -> [TeamItem] {
        func row(_ thread: AgentThread, of owner: AgentThread.ID, isNested: Bool) -> TeamItem {
            TeamItem(kind: .row, thread: thread, isNested: isNested, showsOpener: openers[thread.id] != owner)
        }
        if let focus { return subteam(of: focus).map { row($0, of: focus, isNested: false) } }
        return direct.flatMap { worker -> [TeamItem] in
            let team = subteam(of: worker.id).sorted { Self.isShownFirst($0, $1) }
            let shown = team.prefix(Subteam.limit)
            var items = [TeamItem(kind: .row, thread: worker, isNested: false)]
            items += shown.map { row($0, of: worker.id, isNested: true) }
            if team.count > shown.count {
                let waiting = team.filter(\.isWaiting).count - shown.filter(\.isWaiting).count
                items.append(TeamItem(kind: .more(hidden: team.count - shown.count, waiting: waiting),
                                      thread: worker, isNested: true))
            }
            return items
        }
    }

    /// Önce bekleyen (en eski istek önce), sonra çalışan, sonra biten; son ikisinde en son değişen önce.
    private static func isShownFirst(_ first: AgentThread, _ second: AgentThread) -> Bool {
        let ranks = (first.teamRank(isWaiting: first.isWaiting), second.teamRank(isWaiting: second.isWaiting))
        if ranks.0 != ranks.1 { return ranks.0 < ranks.1 }
        if let a = first.steps.first?.date, let b = second.steps.first?.date { return a < b }
        return first.lastChange > second.lastChange
    }
}

/// Alt ekibin tek düğmesi: "+3 Agent ›". Basınca worker sola geçer, bütün alt ekibi görünür.
struct SubteamMoreRow: View {
    let worker: AgentThread
    let hidden: Int
    let waiting: Int
    @Environment(CardBoard.self) private var board

    private var title: String {
        waiting > 0 ? loc("+\(hidden) Agent, \(waiting) izin bekliyor") : loc("+\(hidden) Agent")
    }

    var body: some View {
        Button { withAnimation(Subteam.animation) { board.focus = worker.id } } label: {
            HStack(spacing: 5) {
                Text(title)
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
            }
        }
        .buttonStyle(Style())
    }

    private struct Style: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            Face(isPressed: configuration.isPressed) { configuration.label }
        }

        private struct Face<Label: View>: View {
            let isPressed: Bool
            @ViewBuilder let label: Label
            @State private var isHovered = false

            var body: some View {
                label
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(isHovered ? 1 : 0.8))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(isPressed ? 0.28 : isHovered ? 0.2 : 0.1)))
                    .contentShape(Rectangle())
                    .scaleEffect(isPressed ? 0.98 : 1)
                    .onHover { isHovered = $0 }
                    .animation(.easeOut(duration: 0.12), value: isHovered)
            }
        }
    }
}

/// Bir worker'ın bütün ekibi görünürken amblemlerin yerinde: "‹ Orkestra › AI sekmesi". Ekibin kalanında bekleyen varsa
/// gizli kalmasın diye sayısı da yazar; ikisi de geri döndürür.
struct SubteamPath: View {
    let lead: AgentThread
    let worker: AgentThread
    let summary: String
    /// Üst ajanda ve ekibin geri kalanında bekleyenler.
    let waitingElsewhere: Int
    @Environment(CardBoard.self) private var board

    var body: some View {
        HStack(spacing: 5) {
            RowGlyphButton(symbol: "chevron.left", title: loc("Geri"), action: back)
            Text(verbatim: lead.displayName + " ›")
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
            Text(verbatim: worker.displayName)
                .fontWeight(.semibold)
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: 6)
            if waitingElsewhere > 0 {
                Button(loc("\(waitingElsewhere) izin daha bekliyor"), action: back)
                    .buttonStyle(RowButtonStyle(isTight: true))
            } else {
                Text(summary)
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize()
            }
        }
        .font(.system(size: 11))
        .frame(height: 24)
    }

    private func back() {
        withAnimation(Subteam.animation) { board.focus = nil }
    }
}

/// Sahibinin satırının altından alt satırlara giden dallar; ana dallarla aynı kalem (`BranchPen`). Sahibinin satırına bağlı
/// çizilir, liste kayınca onunla gider ve listenin kenarında kesilir.
struct SubteamBranches: View {
    /// Sahibinin satırının altından ölçülen, satırların ortası.
    let targets: [(id: String, center: CGFloat, waiting: AgentThread?)]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(targets, id: \.id) { target in
                Elbow(target: target.center)
                    .branchPen(waiting: target.waiting)
            }
        }
        .frame(width: Subteam.indent, height: targets.last?.center ?? 0, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    /// Yukarıdan inip `target` yüksekliğinde sağa kıvrılır.
    private struct Elbow: Shape {
        let target: CGFloat

        func path(in rect: CGRect) -> Path {
            let corner = CGPoint(x: rect.minX + Subteam.branchX, y: rect.minY + target)
            var path = Path()
            path.move(to: CGPoint(x: corner.x, y: rect.minY))
            path.addArc(tangent1End: corner, tangent2End: CGPoint(x: rect.maxX, y: corner.y), radius: BranchPen.radius)
            path.addLine(to: CGPoint(x: rect.maxX, y: corner.y))
            return path
        }
    }
}

/// Ekipteki bütün dalların kalemi.
enum BranchPen {
    static let radius: CGFloat = 9
    static let width: CGFloat = 1.5
    static let waitingWidth: CGFloat = 2
    /// Saydam değil: dallar gövdede üst üste biniyor, saydam gri orada beyaza dönüyordu.
    static let color = Color(white: 0.38)
}

extension Shape {
    /// Bekleyenin dalı ajanının renginde ve ötekilerin üstünde.
    func branchPen(waiting: AgentThread?) -> some View {
        stroke(waiting?.agent.glowColor ?? BranchPen.color, lineWidth: waiting == nil ? BranchPen.width : BranchPen.waitingWidth)
            .zIndex(waiting == nil ? 0 : 1)
    }
}
