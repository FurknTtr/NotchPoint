//
//  CodexTranscript.swift
//  NotchPoint
//

import Foundation

/// Codex'in oturum kaydı (JSONL). Hook'un söylemediği iki şey için okunur: sohbet Codex'te mi açılmış, izinleri kim
/// inceliyor.
nonisolated enum CodexTranscript {
    /// ChatGPT'nin düz sohbeti mi. O da Codex kaydı açıp Codex hook'larını çalıştırıyor; ayıran tek şey kaydın ilk
    /// satırındaki `originator` (Codex'te `Codex Desktop`). İlk satır, ilk hook'tan önce yazılıyor (ölçüldü).
    /// Belgede olmayan bir ad: tanınmayan ya da okunamayan kayıt Codex sayılır, gerçek bir kart gizlenmesin.
    static func isPlainChat(path: String?) -> Bool {
        guard let path, let handle = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? handle.close() }
        // İlk satır ~20 KB (Codex'in talimatları da içinde).
        guard let start = try? handle.read(upToCount: 1 << 18),
              let line = start.split(separator: UInt8(ascii: "\n"), maxSplits: 1).first,
              let entry = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let payload = entry["payload"] as? [String: Any] else { return false }
        return payload["originator"] as? String == "codex_work_desktop"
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
