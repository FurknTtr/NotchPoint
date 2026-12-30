//
//  StepLock.swift
//  NotchPoint
//

import SwiftUI

extension EnvironmentValues {
    /// Az önce başka bir işin yerine geçen, düğmeleri daha basılmayan işler.
    @Entry var lockedSteps: Set<AgentStep.ID> = []
}

/// Bir izin cevaplanınca (ya da üste yenisi gelince) düğmelerin yerine başka bir işinkiler geçiyor; hızlı ikinci basış onu
/// görülmeden onaylamasın diye yeri değişen iş yarım saniye basılmaz. Yeri değişmeyen işler etkilenmez.
struct StepLock: ViewModifier {
    static let duration: Duration = .milliseconds(500)

    @State private var locked: Set<AgentStep.ID> = []
    @State private var release: Task<Void, Never>?

    /// Ekrandaki yer → oradaki iş: sıralar ve ekiplerin satırları, okuma görünümünün üstündeki bekleyenler, sohbetin kendi
    /// içindekiler.
    private var places: [String: AgentStep.ID] {
        let inbox = AgentInbox.shared
        var places: [String: AgentStep.ID] = [:]
        for (index, group) in inbox.groups.enumerated() {
            places["\(index)"] = group.lead.steps.first?.id
            for (row, member) in group.members.prefix(TeamView.rowCount).enumerated() {
                places["\(index).\(row)"] = member.steps.first?.id
            }
        }
        for (index, thread) in inbox.ordered.filter(\.isWaiting).enumerated() {
            places["okuma \(index)"] = thread.steps.first?.id
            for (row, step) in thread.steps.enumerated() { places["\(thread.id) \(row)"] = step.id }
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
