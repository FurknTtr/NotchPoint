//
//  AgentInbox+Groups.swift
//  NotchPoint
//

import Foundation

/// Ekrandaki bir sıra: tek başına bir sohbet ya da üst ajan ve ona bağlı olanlar.
struct ThreadGroup: Identifiable {
    let lead: AgentThread
    /// Bütün katlar: önce bekleyenler (en eski istek önce), sonra çalışanlar, sonra bitenler.
    let members: [AgentThread]
    /// Bağlı sohbet → onu açan, kartı ekranda olan en yakın sohbet. Açanın kartı kalkmışsa bir üsttekine geçer.
    let openers: [AgentThread.ID: AgentThread.ID]

    var id: AgentThread.ID { lead.id }
    var threads: [AgentThread] { [lead] + members }
    var firstWaiting: Date? { threads.compactMap { $0.steps.first?.date }.min() }
}

extension AgentThread {
    /// Önce bekleyenler, sonra çalışanlar, sonra bitenler.
    func teamRank(isWaiting: Bool) -> Int { isWaiting ? 0 : phase == .working ? 1 : 2 }

    /// Ekip içindeki sıra. `waitingSince`: alt ekibinde bekleyen varsa o da sayılır.
    func comes(before other: AgentThread, waitingSince: (AgentThread) -> Date? = { $0.steps.first?.date }) -> Bool {
        let dates = (waitingSince(self), waitingSince(other))
        let ranks = (teamRank(isWaiting: dates.0 != nil), other.teamRank(isWaiting: dates.1 != nil))
        if ranks.0 != ranks.1 { return ranks.0 < ranks.1 }
        if let a = dates.0, let b = dates.1 { return a < b }
        if isPinned != other.isPinned { return isPinned }
        return updated > other.updated
    }
}

extension AgentInbox {
    /// Sohbetin bağlı olduğu üst ajan. İç içe grup yok: onu açanı da başka bir ajan açtıysa en üstteki, kartı ekranda
    /// olanlardan.
    func lead(of thread: AgentThread) -> AgentThread? {
        chain(above: thread).compactMap { card($0, besides: thread) }.last
    }

    /// Altında bağlı sohbet var mı (kendisi de bir ekibin içinde olabilir).
    func hasMembers(_ thread: AgentThread) -> Bool {
        threads.contains { $0.id != thread.id && chain(above: $0).contains(thread.linkKey) }
    }

    /// Onu asıl açan sohbetin kartı; ekranda yoksa `nil`.
    func opener(of thread: AgentThread) -> AgentThread? {
        guard let key = AgentLinks.shared.parent(of: thread.linkKey) else { return nil }
        return card(key, besides: thread)
    }

    private func card(_ linkKey: String, besides thread: AgentThread) -> AgentThread? {
        threads.first { $0.linkKey == linkKey && $0.id != thread.id }
    }

    /// Sohbetin üstü, onun üstü…
    private func chain(above thread: AgentThread) -> [String] {
        var chain: [String] = []
        var next = AgentLinks.shared.parent(of: thread.linkKey)
        while let key = next, key != thread.linkKey, !chain.contains(key) {
            chain.append(key)
            next = AgentLinks.shared.parent(of: key)
        }
        return chain
    }

    /// Ekrandaki sıralar: bekleyeni olan en üstte (en eski istek önce), sonra iğneliler, sonra en son değişen.
    var groups: [ThreadGroup] {
        // Kartı ekranda olan üstler, yakından uzağa.
        let above = Dictionary(threads.map { thread in
            (thread.id, chain(above: thread).compactMap { card($0, besides: thread)?.id })
        }, uniquingKeysWith: { first, _ in first })
        let groups = threads.filter { above[$0.id]?.isEmpty != false }.map { lead in
            let members = threads.filter { above[$0.id]?.last == lead.id }.sorted { $0.comes(before: $1) }
            return ThreadGroup(lead: lead, members: members, openers: above.compactMapValues(\.first))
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

    // MARK: - Elle bağlama

    /// Bu sohbetin elle bağlanabileceği yerler: tek sohbetler ve ekipler. Kendi bağlısı olan hiçbir yere bağlanmaz.
    func linkTargets(for thread: AgentThread) -> [AgentThread] {
        guard !hasMembers(thread) else { return [] }
        let current = lead(of: thread)?.id
        return groups.map(\.lead).filter { $0.id != thread.id && $0.id != current }
    }

    /// `target` bağlı bir sohbetse onun üstüne bağlanır.
    func link(_ id: AgentThread.ID, to target: AgentThread.ID) {
        guard id != target, let thread = threads.first(where: { $0.id == id }), !hasMembers(thread),
              let target = threads.first(where: { $0.id == target }) else { return }
        AgentLinks.shared.link(thread.linkKey, to: (lead(of: target) ?? target).linkKey)
    }

    func detach(_ id: AgentThread.ID) {
        guard let thread = threads.first(where: { $0.id == id }) else { return }
        AgentLinks.shared.detach(thread.linkKey)
    }
}
