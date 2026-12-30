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
    @ObservationIgnored private let file = AppSupport.directory.appending(path: "agent-links.json")

    private init() {
        guard let data = try? Data(contentsOf: file),
              let stored = try? JSONDecoder().decode([String: String].self, from: data) else { return }
        parents = stored
    }

    func parent(of key: String) -> String? {
        parents[key].flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Kişi bağladı.
    func link(_ key: String, to parent: String) {
        set(key, parent)
    }

    /// Kişi ayırdı.
    func detach(_ key: String) {
        set(key, "")
    }

    /// Kendiliğinden bağlama: kişi bu sohbeti daha önce bağladıysa ya da ayırdıysa onun kararı kalır.
    func adopt(_ key: String, by parent: String) {
        if parents[key] == nil { set(key, parent) }
    }

    /// Bağ kurulduğunda değişmeyen kimlik daha okunmamıştı; kayıt yeni kimliğe geçer.
    func rename(_ old: String, to new: String) {
        guard old != new else { return }
        for (key, parent) in parents where parent == old { set(key, new) }
        guard let parent = parents.removeValue(forKey: old) else { return }
        set(new, parent)
    }

    private func set(_ key: String, _ parent: String) {
        guard parents[key] != parent else { return }
        parents[key] = parent
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(parents).write(to: file, options: .atomic)
    }
}
