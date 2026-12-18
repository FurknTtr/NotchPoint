//
//  CodexTranscript.swift
//  NotchPoint
//

import Foundation

/// Codex'in oturum kaydı (JSONL). Hook'un söylemediği tek şey için okunur: izinleri kim inceliyor.
nonisolated enum CodexTranscript {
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
