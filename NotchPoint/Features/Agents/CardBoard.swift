//
//  CardBoard.swift
//  NotchPoint
//

import SwiftUI

/// AI sekmesinin ekran durumu: hangi sohbet okunuyor, hangi satırın düğmeleri açık, ne sürükleniyor. Panel kapanınca gider.
@Observable
final class CardBoard {
    nonisolated static let space = "agents"

    /// Bütün panelde okunan sohbet.
    var reading: AgentThread.ID?
    /// ⋯ ile düğmeleri açık olan; aynı anda bir tane.
    var openMenu: AgentThread.ID?
    /// İğneler dolu, bunun için hangisinin kalkacağı soruluyor.
    var asksPin: AgentThread.ID?
    /// Ajan adının ipucu üste çıkan satır; ipucu üstteki satırın altında kalmasın diye öne alınır.
    var hintAbove: AgentThread.ID?
    /// Sola geçip bütün alt ekibi gösterilen worker.
    var focus: AgentThread.ID?

    /// İmlecin üstünde olduğu bağlı sohbet: satırı ve amblemi birlikte parlar.
    private(set) var highlighted: AgentThread.ID?

    func highlight(_ id: AgentThread.ID, _ isInside: Bool) {
        if isInside { highlighted = id } else if highlighted == id { highlighted = nil }
    }

    func open(_ id: AgentThread.ID) {
        openMenu = nil
        reading = id
    }

    // MARK: - Sürükleyip bağlama

    enum Drop: Equatable {
        case link(to: AgentThread.ID)
        case detach
    }

    private(set) var dragged: AgentThread.ID?
    private(set) var location: CGPoint = .zero
    /// Ekrandaki sıraların yeri (`space` düzleminde), üst ajanın kimliğiyle.
    @ObservationIgnored var frames: [AgentThread.ID: CGRect] = [:]

    /// İmlecin olduğu yere bırakılırsa ne olur. Kendi ekibinin içinde bir şey olmaz.
    var drop: Drop? {
        let inbox = AgentInbox.shared
        guard let thread = inbox.threads.first(where: { $0.id == dragged }) else { return nil }
        let lead = inbox.lead(of: thread)?.id
        let over = inbox.groups.first { frames[$0.id]?.contains(location) == true }?.id
        if over == thread.id || (over != nil && over == lead) { return nil }
        if let over { return inbox.hasMembers(thread) ? nil : .link(to: over) }
        return lead == nil ? nil : .detach
    }

    func drag(_ id: AgentThread.ID, to location: CGPoint) {
        dragged = id
        self.location = location
    }

    func endDrag() {
        let drop = drop
        withAnimation(.snappy) {
            switch drop {
            case .link(let target): dragged.map { AgentInbox.shared.link($0, to: target) }
            case .detach: dragged.map(AgentInbox.shared.detach)
            case nil: break
            }
            dragged = nil
        }
    }
}

extension View {
    /// Kartı tutup başka bir kartın üstüne (bağlanır; kendi bağlısı varsa bağlanmaz) ya da ekibin dışına (ayrılır) sürükleme.
    func cardDrag(_ id: AgentThread.ID, board: CardBoard) -> some View {
        opacity(board.dragged == id ? 0.4 : 1)
            .highPriorityGesture(DragGesture(minimumDistance: 8, coordinateSpace: .named(CardBoard.space))
                .onChanged { board.drag(id, to: $0.location) }
                .onEnded { _ in board.endDrag() })
    }

    /// Bırakma yeri olarak sıranın kendisi.
    func cardFrame(_ id: AgentThread.ID, board: CardBoard) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named(CardBoard.space)) } action: { board.frames[id] = $0 }
            .onDisappear { board.frames[id] = nil }
    }
}

/// Sürüklerken imlecin altındaki ad ve bağlanacağı yerin çerçevesi (Dosyalar'daki desk taşıma gibi).
struct CardDragOverlay: View {
    let board: CardBoard

    var body: some View {
        let drop = board.drop
        ZStack {
            if case .link(let target) = drop, let frame = board.frames[target] {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.white.opacity(0.1))
                    .strokeBorder(.white.opacity(0.5), lineWidth: 1.5)
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                    .transition(.opacity)
            }
            if let thread = AgentInbox.shared.threads.first(where: { $0.id == board.dragged }) {
                HStack(spacing: 6) {
                    Circle().fill(thread.agent.glowColor).frame(width: 8, height: 8)
                    Text(verbatim: thread.displayName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: 200)
                .frame(height: 24)
                .fixedSize(horizontal: true, vertical: false)
                .background(Capsule().fill(Color(white: 0.18)))
                .shadow(color: .black.opacity(0.5), radius: 5, y: 2)
                .position(board.location)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.12), value: drop)
    }
}
