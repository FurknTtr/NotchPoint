//
//  StepPreface.swift
//  NotchPoint
//

import Foundation

/// Ajanın soruyu ya da izni istemeden hemen önce yazdığı metin. Hook'ta yok, oturum kaydından okunur. Sadece o isteğe ait
/// olan alınır: bu istekten önce hiçbir şey yazmadıysa `nil`, eski bir metin gösterilmez.
nonisolated enum StepPreface {
    private enum Lookup {
        /// İstek kayda daha yazılmamış.
        case pending
        case found(String?)
    }

    /// Claude: metin, isteğin çağrısıyla aynı mesajda (`message.id`), ondan önceki satırda. `target`: `AgentStep.target`.
    @concurrent
    static func claude(path: String, target: String) async -> String? {
        await retry {
            var answered: Set<String> = []
            var message: String?
            var texts: [String] = []
            for line in tail(path).reversed() {
                guard let entry = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                      let body = entry["message"] as? [String: Any], let blocks = body["content"] as? [[String: Any]] else { continue }
                for block in blocks.reversed() {
                    switch block["type"] as? String {
                    case "tool_result":
                        if let id = block["tool_use_id"] as? String { answered.insert(id) }
                    case "tool_use" where message == nil:
                        // Aynı iş daha önce de istenmiş olabilir; sonucu yazılmış olan bu istek değil.
                        guard let id = block["id"] as? String, !answered.contains(id), let tool = block["name"] as? String,
                              AgentInbox.claudeTarget(tool: tool, input: block["input"] as? [String: Any] ?? [:]) == target
                        else { continue }
                        message = body["id"] as? String
                    case "text" where message != nil && body["id"] as? String == message:
                        texts.insert(block["text"] as? String ?? "", at: 0)
                    default:
                        break
                    }
                }
                // Aynı mesajın işleri yan yana çalışınca araya sonuç satırları girebiliyor; onlar mesajı bitirmez.
                if let message, entry["type"] as? String == "assistant", body["id"] as? String != message { break }
            }
            return message == nil ? .pending : .found(clean(texts.joined(separator: "\n\n")))
        }
    }

    /// Gemini: metin ile çağrı aynı adımda (`PLANNER_RESPONSE`). Kayıt isteğin hook'undan 30 ms önce yazılmıştı (ölçüldü).
    @concurrent
    static func gemini(conversation: String, tool: String) async -> String? {
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: ".gemini/antigravity/brain/\(conversation)/.system_generated/logs/transcript.jsonl").path(percentEncoded: false)
        return await retry { gemini(lines: tail(path), tool: tool) }
    }

    private static func gemini(lines: [Data], tool: String) -> Lookup {
        var finished = 0
        for line in lines.reversed() {
            guard let step = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
            switch step["type"] as? String {
            case "PLANNER_RESPONSE":
                // Bütün çağrıları bitmiş adım önceki istektir, yenisi daha yazılmamış.
                let calls = (step["tool_calls"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
                guard calls.contains(tool), finished < calls.count else { return .pending }
                return .found(clean(step["content"] as? String ?? ""))
            case "USER_INPUT":
                return .pending
            case "GENERIC" where step["status"] as? String != "RUNNING":
                finished += 1
            default:
                break
            }
        }
        return .pending
    }

    private static func retry(_ look: () -> Lookup) async -> String? {
        for _ in 0..<6 {
            if case .found(let text) = look() { return text }
            try? await Task.sleep(for: .milliseconds(300))
            if Task.isCancelled { return nil }
        }
        return nil
    }

    private static func clean(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : String(text.prefix(20_000))
    }

    /// Kayıt onlarca MB olabiliyor, sadece sonu okunur. Yarım kalan ilk satır çözülemez, atlanır.
    private static func tail(_ path: String) -> [Data] {
        guard let handle = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? handle.close() }
        let length: UInt64 = 1 << 20
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > length ? size - length : 0)
        return ((try? handle.readToEnd()) ?? Data()).split(separator: UInt8(ascii: "\n"))
    }
}
