//
//  CodexTranscript.swift
//  NotchPoint
//

import Foundation

/// Codex'in oturum kayıtları (JSONL). Hook'un söylemediği şeyler için okunur: sohbet Codex'te mi açılmış, izinleri kim
/// inceliyor, adı ne.
nonisolated enum CodexTranscript {
    /// Bütün sohbetlerin adları, Codex'in kendi listesinden (aynı kimliğin son satırı geçerli).
    static func titles() -> [String: String] {
        let file = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/session_index.jsonl")
        guard let data = try? Data(contentsOf: file) else { return [:] }
        var titles: [String: String] = [:]
        for line in data.split(separator: UInt8(ascii: "\n")) {
            guard let entry = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let id = entry["id"] as? String, let name = entry["thread_name"] as? String else { continue }
            titles[id] = name
        }
        return titles
    }

    /// ChatGPT'nin düz sohbeti mi. O da Codex kaydı açıp Codex hook'larını çalıştırıyor; ayıran tek şey kaydın ilk
    /// satırındaki `originator` (Codex'te `Codex Desktop`). İlk satır, ilk hook'tan önce yazılıyor (ölçüldü).
    /// Belgede olmayan bir ad: tanınmayan ya da okunamayan kayıt Codex sayılır, gerçek bir kart gizlenmesin.
    static func isPlainChat(path: String?) -> Bool {
        header(path: path)?["originator"] as? String == "codex_work_desktop"
    }

    /// Bu sohbeti açan ajanın sohbeti. Kaynak `subagent.thread_spawn` olmalı; Codex'in kendi onay denetçisi de alt ajan
    /// sayılıyor ama onda başka bir ad (`other: guardian`) var. Gerçek örneği görülmedi, alan adları Codex'in programından.
    static func parent(path: String?) -> String? {
        let source = header(path: path)?["source"] as? [String: Any]
        let spawn = (source?["subagent"] as? [String: Any])?["thread_spawn"] as? [String: Any]
        return spawn?["parent_thread_id"] as? String
    }

    private static func header(path: String?) -> [String: Any]? {
        guard let path, let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        // İlk satır ~20 KB (Codex'in talimatları da içinde).
        guard let start = try? handle.read(upToCount: 1 << 18),
              let line = start.split(separator: UInt8(ascii: "\n"), maxSplits: 1).first,
              let entry = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return nil }
        return entry["payload"] as? [String: Any]
    }

    /// Sohbet "benim yerime onayla" modunda mı (Codex izinleri kendi denetçisine soruyor; uygulamanın varsayılanı).
    /// Ayar her turda kayda yeniden yazılıyor, sondaki geçerli. Okunamazsa `false`: sormak, sessiz kalmaktan iyi.
    @concurrent
    static func reviewsAutomatically(path: String?) async -> Bool {
        guard let path, let handle = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? handle.close() }
        let lookBack: UInt64 = 4 << 20
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > lookBack ? size - lookBack : 0)
        guard let data = try? handle.readToEnd() else { return false }
        for line in data.split(separator: UInt8(ascii: "\n")).reversed()
        where line.range(of: Data("\"approvals_reviewer\"".utf8)) != nil {
            guard let entry = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let payload = entry["payload"] as? [String: Any] else { continue }
            let settings = payload["thread_settings"] as? [String: Any] ?? payload
            if let reviewer = settings["approvals_reviewer"] as? String { return reviewer != "user" }
        }
        return false
    }
}
