//
//  ThreadOrigin.swift
//  NotchPoint
//

import Foundation

/// Sohbetin değişmeyen kimliği ve (başka bir ajan açtıysa) onu açan sohbet; her ajanın kendi kaydından okunur. Hook'ta yok.
nonisolated struct ThreadOrigin: Sendable {
    let stableID: String
    /// `nil`: kişi açmış ya da çatallamış.
    let parent: String?
    /// Uygulamaya göre sohbetin bugünkü kart kimliği (Claude değiştirebiliyor).
    let currentID: String
    /// Açan sohbetin uygulamadaki adı.
    var parentName: String?

    /// `nil`: kaydı okunamadı, sohbet tek başına durur.
    @concurrent
    static func find(agent: CodingAgent, id: String, hostSession: String?, transcript: String?) async -> ThreadOrigin? {
        switch agent {
        case .claudeCode: hostSession.flatMap { claude(id: id, hostSession: $0) }
        case .codex: ThreadOrigin(stableID: id, parent: CodexTranscript.parent(path: transcript), currentID: id)
        case .antigravity: ThreadOrigin(stableID: id, parent: GeminiConversations.parent(of: id), currentID: id)
        }
    }

    /// Claude uygulamasının oturum kaydı: `claude-code-sessions/<hesap>/<kurum>/local_….json`. Claude Code'un kendi kimliği
    /// oturum sürerken değişebiliyor, uygulamanınki (`local_…`) değişmiyor.
    private static func claude(id: String, hostSession: String) -> ThreadOrigin? {
        let root = URL.applicationSupportDirectory.appending(path: "Claude/claude-code-sessions")
        func folders(in url: URL) -> [URL] {
            (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        }
        let accounts = folders(in: root).flatMap(folders)
        func record(_ session: String) -> [String: Any]? {
            accounts.lazy.compactMap { try? Data(contentsOf: $0.appending(path: session + ".json")) }.first
                .flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
        }
        guard let own = record(hostSession) else { return nil }
        // Oturumun içinden terminalle açılan Claude da aynı `local_…` kimliğini miras alıyor; o, bu sohbet değil.
        let ids = [own["cliSessionId"], own["lastAssistantCliSessionId"]].compactMap { $0 as? String }
            + (own["priorCliSessionIds"] as? [String] ?? [])
        // Yeni açılan oturumda kimlik kayda biraz sonra yazılabiliyor; hiç yazılmamışken gelen ilk olay oturumun kendisidir.
        guard ids.isEmpty || ids.contains(id) else { return nil }
        // Kullanıcının çatalında da `spawnedFrom` var, `userFork` ile ayrılıyor (ölçüldü).
        let spawn = own["spawnedFrom"] as? [String: Any]
        let isAgentMade = spawn?["sideSession"] as? Bool == true && spawn?["userFork"] as? Bool != true
        let parent = isAgentMade ? spawn?["sessionId"] as? String : nil
        return ThreadOrigin(stableID: hostSession, parent: parent, currentID: own["cliSessionId"] as? String ?? id,
                            parentName: parent.flatMap(record)?["title"] as? String)
    }
}
