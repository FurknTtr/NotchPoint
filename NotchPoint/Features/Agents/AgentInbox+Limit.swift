//
//  AgentInbox+Limit.swift
//  NotchPoint
//

import Foundation

extension AgentThread {
    /// Bitti, durdu ya da hata verdi ve bir şey beklemiyor. Çalışan ve bekleyen hiç düşmez.
    var isSettled: Bool { phase != .working && !isWaiting }
    /// En son değiştiği an; bitişi her zaman olayla gelmiyor (çentikten durdurma, kayıttan görülen kesilme).
    var lastChange: Date { max(updated, phaseSince) }
}

/// Kaç kart durur. Sadece bitenler sayılır; sınır aşılınca en eski biten düşer, yani az önce biten hep kalır.
extension AgentInbox {
    /// Biten sıralar: tek sohbet ya da (kaç bağlısı olursa olsun) bir ekip.
    private static let maxSettled = 12
    private static let maxMembers = 20
    /// Ekip dolu olsa da bu kadar yeni biten bağlı kalır, görülmeden kaybolmasın.
    private static let freshness: TimeInterval = 10 * 60
    /// "Çalışıyor" görünüp bu kadar ses çıkarmayan kart takılı kalmıştır.
    private static let maxSilence: TimeInterval = 12 * 60 * 60

    func trimThreads(now: Date = .now) {
        stopSilent(now: now)

        for group in groups {
            let members = group.members.filter { !$0.isPinned }
            // Kendi alt ekibi olan önce düşmez; düşerse altındakiler açansız kalırdı.
            let settled = members.filter { $0.isSettled && group.subteam(of: $0.id).isEmpty }.sorted { $0.lastChange < $1.lastChange }
            let isLastFresh = settled.last.map { now.timeIntervalSince($0.lastChange) < Self.freshness } ?? false
            settled.dropLast(isLastFresh ? 1 : 0).prefix(max(0, members.count - Self.maxMembers)).forEach { dismissThread($0.id) }
        }

        // İçinde iğneli, çalışan ya da bekleyen olan ekip sayılmaz; düşen ekip bütün düşer, üst ajanı tek başına gitmez.
        func lastChange(_ group: ThreadGroup) -> Date { group.threads.map(\.lastChange).max() ?? .distantPast }
        let settled = groups.filter { $0.threads.allSatisfy { $0.isSettled && !$0.isPinned } }
            .sorted { lastChange($0) < lastChange($1) }
        settled.prefix(max(0, settled.count - Self.maxSettled)).flatMap(\.threads).forEach { dismissThread($0.id) }
    }

    // MARK: - Takılı kalan

    /// Ajandan bir olay geldi (kartı değiştirmeyen araç olayları da). Takılı sanılan kart yeniden çalışıyor görünür.
    func noteEvent(_ id: AgentThread.ID) {
        let id = cardID(id)
        lastEvents[id] = .now
        if silenced.remove(id) != nil { update(id) { Self.setPhase(.working, of: &$0) } }
    }

    /// Yeni olay gelmese de fark edilsin.
    func watchSilence() {
        Task { [weak self] in
            while let self {
                trimThreads()
                try? await Task.sleep(for: .seconds(600))
            }
        }
    }

    private func stopSilent(now: Date) {
        for thread in threads where thread.phase == .working && !thread.isWaiting {
            let last = max(lastEvents[thread.id] ?? .distantPast, thread.lastChange)
            guard now.timeIntervalSince(last) > Self.maxSilence else { continue }
            markSilent(thread.id, since: last)
        }
    }
}
