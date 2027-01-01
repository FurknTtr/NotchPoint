//
//  StepLock.swift
//  NotchPoint
//

import SwiftUI

extension EnvironmentValues {
    /// Az önce başka bir işin yerine geçen, düğmeleri daha basılmayan işler ve tur sonu soruları.
    @Entry var lockedSteps: Set<UUID> = []
}

/// Bir izin cevaplanınca (ya da üste yenisi gelince) düğmelerin yerine başka bir işinkiler geçiyor; hızlı ikinci basış onu
/// görülmeden onaylamasın diye yeri değişen iş yarım saniye basılmaz. Yeri değişmeyen işler etkilenmez. Tur sonu sorusunun
/// düğmeleri de öyle: ikinci basış başka bir sohbete cevap göndermesin.
struct StepLock: ViewModifier {
    static let duration: Duration = .milliseconds(500)

    let board: CardBoard
    @State private var locked: Set<UUID> = []
    @State private var release: Task<Void, Never>?

    /// Ekrandaki yer → oradaki iş ya da soru: sıralar ve ekiplerin satırları, okuma görünümünde sohbetin kendi içindekiler.
    private var places: [String: UUID] {
        let inbox = AgentInbox.shared
        var places: [String: UUID] = [:]
        func shown(_ thread: AgentThread) -> UUID? { thread.steps.first?.id ?? thread.shownClosingQuestion?.id }
        for (index, group) in inbox.groups.enumerated() {
            let focus = group.focused(board.focus)
            places["\(index)"] = shown(focus ?? group.lead)
            for (row, item) in group.items(focus: focus?.id).enumerated() {
                if case .row = item.kind { places["\(index).\(row)"] = shown(item.thread) }
            }
        }
        for thread in inbox.threads {
            for (row, step) in thread.steps.enumerated() { places["\(thread.id) \(row)"] = step.id }
            // Okuma görünümünde soru bekleyen işlerin altında durur, onlar kalkınca yukarı kayar.
            if thread.phase != .working, let question = thread.closingQuestion { places["\(thread.id) \(thread.steps.count)"] = question.id }
        }
        return places
    }

    func body(content: Content) -> some View {
        content
            .environment(\.lockedSteps, locked)
            .onChange(of: places) { old, new in
                let moved = Set(new.filter { old[$0.key] != $0.value }.values)
                guard !moved.isEmpty else { return }
                locked.formUnion(moved)
                release?.cancel()
                release = Task {
                    try? await Task.sleep(for: Self.duration)
                    if !Task.isCancelled { locked = [] }
                }
            }
    }
}
