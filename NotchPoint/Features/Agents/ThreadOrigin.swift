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
        let file = folders(in: root).flatMap(folders).map { $0.appending(path: hostSession + ".json") }
            .first { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
        guard let file, let data = try? Data(contentsOf: file),
              let record = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        // Oturumun içinden terminalle açılan Claude da aynı `local_…` kimliğini miras alıyor; o, bu sohbet değil.
        let own = [record["cliSessionId"], record["lastAssistantCliSessionId"]].compactMap { $0 as? String }
            + (record["priorCliSessionIds"] as? [String] ?? [])
        guard own.contains(id) else { return nil }
        // Kullanıcının çatalında da `spawnedFrom` var, `userFork` ile ayrılıyor (ölçüldü).
        let spawn = record["spawnedFrom"] as? [String: Any]
        let isAgentMade = spawn?["sideSession"] as? Bool == true && spawn?["userFork"] as? Bool != true
        return ThreadOrigin(stableID: hostSession, parent: isAgentMade ? spawn?["sessionId"] as? String : nil,
                            currentID: record["cliSessionId"] as? String ?? id)
    }
}
