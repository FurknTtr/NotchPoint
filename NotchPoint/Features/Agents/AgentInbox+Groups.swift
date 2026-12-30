//
//  AgentInbox+Groups.swift
//  NotchPoint
//

import Foundation

/// Ekrandaki bir sıra: tek başına bir sohbet ya da üst ajan ve ona bağlı olanlar.
struct ThreadGroup: Identifiable {
    let lead: AgentThread
    /// Önce bekleyenler (en eski istek önce), sonra çalışanlar, sonra bitenler.
    let members: [AgentThread]

    var id: AgentThread.ID { lead.id }
    var threads: [AgentThread] { [lead] + members }
    var firstWaiting: Date? { threads.compactMap { $0.steps.first?.date }.min() }
}

extension AgentInbox {
    /// Sohbetin bağlı olduğu üst ajan. İç içe grup yok: üstün de üstü varsa en üstteki, kartı ekranda olanlardan.
    func lead(of thread: AgentThread) -> AgentThread? {
        var lead: AgentThread?
        var seen: Set<String> = [thread.linkKey]
        var next = AgentLinks.shared.parent(of: thread.linkKey)
        while let key = next, seen.insert(key).inserted {
            if let found = threads.first(where: { $0.linkKey == key && $0.id != thread.id }) { lead = found }
            next = AgentLinks.shared.parent(of: key)
        }
        return lead
    }

    /// Ekrandaki sıralar: bekleyeni olan en üstte (en eski istek önce), sonra iğneliler, sonra en son değişen.
    var groups: [ThreadGroup] {
        let leads = Dictionary(threads.compactMap { thread in lead(of: thread).map { (thread.id, $0.id) } }, uniquingKeysWith: { first, _ in first })
        let groups = threads.filter { leads[$0.id] == nil }.map { lead in
            ThreadGroup(lead: lead, members: threads.filter { leads[$0.id] == lead.id }.sorted { Self.isBefore($0, $1) })
        }
        func latest(_ group: ThreadGroup) -> Date { group.threads.map(\.updated).max() ?? .distantPast }
        return groups.sorted { first, second in
            switch (first.firstWaiting, second.firstWaiting) {
            case let (a?, b?): return a < b
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): break
            }
            switch (first.lead.pinnedAt, second.lead.pinnedAt) {
            case let (a?, b?): return a < b
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return latest(first) > latest(second)
            }
        }
    }

    private static func isBefore(_ first: AgentThread, _ second: AgentThread) -> Bool {
        func rank(_ thread: AgentThread) -> Int { thread.isWaiting ? 0 : thread.phase == .working ? 1 : 2 }
        if rank(first) != rank(second) { return rank(first) < rank(second) }
        if let a = first.steps.first?.date, let b = second.steps.first?.date { return a < b }
        if first.isPinned != second.isPinned { return first.isPinned }
        return first.updated > second.updated
    }

    // MARK: - Elle bağlama

    /// Bu sohbetin bağlanabileceği üst ajanlar: kendisi ve zaten bağlı olduğu dışındaki bütün sıralar.
    func linkTargets(for thread: AgentThread) -> [AgentThread] {
        let current = lead(of: thread)?.id
        return groups.map(\.lead).filter { $0.id != thread.id && $0.id != current }
    }

    /// `target` bağlı bir sohbetse onun üstüne bağlanır. Bağlananın kendi bağlıları da onunla gelir.
    func link(_ id: AgentThread.ID, to target: AgentThread.ID) {
        guard let thread = threads.first(where: { $0.id == id }), let target = threads.first(where: { $0.id == target }) else { return }
        let lead = lead(of: target) ?? target
        guard lead.id != id else { return }
        AgentLinks.shared.link(thread.linkKey, to: lead.linkKey)
    }

    func detach(_ id: AgentThread.ID) {
        guard let thread = threads.first(where: { $0.id == id }) else { return }
        AgentLinks.shared.detach(thread.linkKey)
    }
}
