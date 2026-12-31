//
//  AgentLinks.swift
//  NotchPoint
//

import Foundation

/// Hangi sohbetin hangisine bağlı olduğu. Sadece görünüş: ajanlara bir şey gönderilmez. Diskte durur
/// (`agent-links.json`), kişi ayırana kadar kalır; üst ajanın kartı kalksa da kart geri gelince yeniden görünür.
@Observable
final class AgentLinks {
    static let shared = AgentLinks()

    /// Sohbet → üstü (`AgentThread.linkKey`). Boş yazı: kişi ayırdı, bir daha kendiliğinden bağlanmaz.
    private var parents: [String: String] = [:]
    /// İlk kez gelip daha görülmeyenler ("Yeni").
    private var newcomers: Set<String> = []
    /// Uygulama açıldığından beri kartı gelmiş olanlar; kalkıp geri gelen kart yeniden "Yeni" olmaz. Diske yazılmaz.
    @ObservationIgnored private var arrived: Set<String> = []
    /// Ekranda görülenler; panel kapanınca "Yeni" kalkar.
    @ObservationIgnored private var seen: Set<String> = []
    @ObservationIgnored private let file = AppSupport.directory.appending(path: "agent-links.json")

    private init() {
        guard let data = try? Data(contentsOf: file),
              let stored = try? JSONDecoder().decode([String: String].self, from: data) else { return }
        // Kendine bağlı kayıt anlamsız; aynı sohbetin iki kartı birbirine bağlanınca yazılabiliyordu.
        parents = stored.filter { $0.key != $0.value }
    }

    func parent(of key: String) -> String? {
        parents[key].flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Kişi bağladı.
    func link(_ key: String, to parent: String) {
        newcomers.remove(key)
        set(key, parent)
    }

    /// Kişi ayırdı.
    func detach(_ key: String) {
        newcomers.remove(key)
        set(key, "")
    }

    /// Kendiliğinden bağlama: kişi bu sohbeti daha önce bağladıysa ya da ayırdıysa onun kararı kalır.
    func adopt(_ key: String, by parent: String) {
        guard parents[key] == nil, key != parent else { return }
        set(key, parent)
    }

    // MARK: - "Yeni"

    func isNew(_ key: String) -> Bool { newcomers.contains(key) }

    /// Kart açıldı.
    func cardArrived(_ key: String) {
        if arrived.insert(key).inserted { newcomers.insert(key) }
    }

    /// Satırı ya da kartı ekranda.
    func markSeen(_ keys: [String]) {
        seen.formUnion(newcomers.intersection(keys))
    }

    func panelDidClose() {
        guard !seen.isEmpty else { return }
        newcomers.subtract(seen)
        seen = []
    }

    /// Kart geldiğinde ya da bağlandığında değişmeyen kimlik daha okunmamıştı; kayıt ve "Yeni" ona geçer.
    func rename(_ old: String, to new: String) {
        guard old != new else { return }
        // Aynı sohbet daha önce başka bir iç kimlikle gelmişse bu yeni bir kart değil.
        let isFirst = arrived.insert(new).inserted
        if newcomers.remove(old) != nil, isFirst { newcomers.insert(new) }
        if seen.remove(old) != nil { seen.insert(new) }
        for (key, parent) in parents where parent == old { set(key, new) }
        guard let parent = parents.removeValue(forKey: old) else { return }
        set(new, parent)
    }

    private func set(_ key: String, _ parent: String) {
        guard key != parent, parents[key] != parent else { return }
        parents[key] = parent
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(parents).write(to: file, options: .atomic)
    }
}
