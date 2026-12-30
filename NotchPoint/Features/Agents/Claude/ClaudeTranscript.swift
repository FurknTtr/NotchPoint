//
//  ClaudeTranscript.swift
//  NotchPoint
//

import Foundation

/// Claude'un oturum kaydını (JSONL) tur sürerken izler. Gerekli çünkü hook'ların haber vermediği iki şey var
/// (ölçüldü): Claude'un kendi penceresinden verilen cevap (özellikle ret) ve turun kesilmesi (ret ya da Durdur;
/// `Stop` gelmiyor). İkisi de kayda hemen yazılıyor. Kayıt onlarca MB olabiliyor, sadece sonu ve yeni yazılanlar okunur.
nonisolated enum ClaudeTranscript {
    enum Event: Sendable {
        /// Bir işin sonucu yazıldı (onaylandı, reddedildi ya da izinsiz çalıştı).
        case answered(target: String, at: Date)
        case interrupted
    }

    /// İzin sorulurken işin çağrısı kayda yeni yazılmış oluyor; bu kadar geriden başlamak yeter.
    private static let lookBack: UInt64 = 1 << 20
    private static let timeFormat = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    /// Görev iptal edilene kadar izler; sadece `start`tan sonra yazılanları bildirir.
    @concurrent
    static func follow(path: String, since start: Date, onEvent: @MainActor @Sendable (Event) -> Void) async {
        // Yeni oturumda dosya ilk mesajla birlikte oluşuyor.
        var opened: FileHandle?
        while opened == nil {
            opened = FileHandle(forReadingAtPath: path)
            if opened == nil { try? await Task.sleep(for: .seconds(1)) }
            if Task.isCancelled { return }
        }
        guard let handle = opened else { return }
        defer { try? handle.close() }

        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > lookBack ? size - lookBack : 0)
        var pending = Data()
        var calls: [String: String] = [:]
        while !Task.isCancelled {
            if let data = try? handle.readToEnd(), !data.isEmpty {
                pending.append(data)
                // Son satır yarım yazılmış olabilir, tamamlanmasını bekler.
                if let end = pending.lastIndex(of: UInt8(ascii: "\n")) {
                    for line in pending[...end].split(separator: UInt8(ascii: "\n")) {
                        guard let event = event(in: line, calls: &calls, since: start) else { continue }
                        if Task.isCancelled { return }
                        await onEvent(event)
                    }
                    pending = Data(pending[pending.index(after: end)...])
                }
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// Oturumun başlığı (`custom-title` satırı). Kayda sık sık yeniden yazılıyor; sondaki geçerli.
    @concurrent
    static func title(path: String) async -> String? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > lookBack ? size - lookBack : 0)
        guard let data = try? handle.readToEnd() else { return nil }
        for line in data.split(separator: UInt8(ascii: "\n")).reversed()
        where line.range(of: Data("\"custom-title\"".utf8)) != nil {
            if let entry = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
               entry["type"] as? String == "custom-title",
               let title = entry["customTitle"] as? String, !title.isEmpty { return title }
        }
        return nil
    }

    /// Oturumun ilk mesajı `text` ile aynı mı. Yeni oturumda kayıt daha yazılmamış olabilir, o zaman da ilktir.
    @concurrent
    static func isFirstPrompt(_ text: String, path: String) async -> Bool {
        guard let handle = FileHandle(forReadingAtPath: path) else { return true }
        defer { try? handle.close() }
        guard let start = try? handle.read(upToCount: Int(lookBack)) else { return true }
        for line in start.split(separator: UInt8(ascii: "\n")) {
            guard let entry = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], entry["type"] as? String == "user",
                  entry["isMeta"] as? Bool != true, let content = (entry["message"] as? [String: Any])?["content"] else { continue }
            let first = content as? String
                ?? (content as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
            return first.contains(text)
        }
        return true
    }

    private static func event(in line: Data, calls: inout [String: String], since start: Date) -> Event? {
        guard line.range(of: Data("\"tool_".utf8)) != nil || line.range(of: Data("[Request interrupted".utf8)) != nil,
              let entry = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let content = (entry["message"] as? [String: Any])?["content"] else { return nil }
        let blocks = content as? [[String: Any]] ?? [["type": "text", "text": content as? String ?? ""]]
        let time = (entry["timestamp"] as? String).flatMap { try? timeFormat.parse($0) }
        for block in blocks {
            switch block["type"] as? String {
            case "tool_use":
                if let id = block["id"] as? String, let tool = block["name"] as? String {
                    calls[id] = AgentInbox.claudeTarget(tool: tool, input: block["input"] as? [String: Any] ?? [:])
                }
            case "tool_result":
                if let time, time > start, let id = block["tool_use_id"] as? String, let target = calls[id] {
                    return .answered(target: target, at: time)
                }
            case "text":
                // Alt ajanın kesilmesi ana turun kesilmesi değil.
                if let time, time > start, entry["type"] as? String == "user", entry["isSidechain"] as? Bool != true,
                   (block["text"] as? String ?? "").hasPrefix("[Request interrupted by user") {
                    return .interrupted
                }
            default:
                break
            }
        }
        return nil
    }
}
