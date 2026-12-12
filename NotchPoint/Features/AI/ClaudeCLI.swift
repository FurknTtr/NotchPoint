//
//  ClaudeCLI.swift
//  NotchPoint
//

import Foundation

/// Bilgisayardaki resmi Claude Code komutunu (`claude -p`, "headless" mod) çalıştırır.
/// NotchPoint oturum bilgilerine dokunmaz; komut kendi girişini (kullanıcının aboneliği) kullanır.
///
/// Güvenlik: Claude Code normalde dosya okuyup yazabilen, komut çalıştırabilen bir ajandır.
/// Hızlı soru için tüm araçları kapatılır (`--tools ""`) ve boş bir klasörde çalıştırılır.
nonisolated enum ClaudeCLI {
    static let models: [AIModelOption] = [
        AIModelOption(id: "fable", title: "Fable"),
        AIModelOption(id: "opus", title: "Opus"),
        AIModelOption(id: "sonnet", title: "Sonnet"),
        AIModelOption(id: "haiku", title: "Haiku"),
    ]
    static let effortLevels = ["low", "medium", "high", "xhigh", "max"]

    /// Uygulamalar kabuk PATH'ini görmediği için bilinen kurulum yerlerine bakılır.
    static func locate() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
        return [
            "\(home)/.local/bin/claude",
            "\(home)/.claude/local/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
        ]
        .first { FileManager.default.isExecutableFile(atPath: $0) }
        .map { URL(filePath: $0) }
    }

    /// - Parameter allowFileReading: Soruya dosya eklendiyse sadece okuma aracı (`Read`) açılır;
    ///   yazma ve komut çalıştırma her zaman kapalı. Ekler çalışma klasörünün içindedir.
    /// - Parameter allowWeb: İnternette arama (`WebSearch`) ve sayfa okuma (`WebFetch`) açılır.
    static func ask(
        _ prompt: String,
        model: String,
        effort: String,
        resumeSessionID: String?,
        workingDirectory: URL,
        allowFileReading: Bool,
        allowWeb: Bool = false
    ) -> AsyncThrowingStream<AIEvent, Error> {
        guard let executable = locate() else {
            return AsyncThrowingStream { $0.finish(throwing: CLIError.notFound("Claude CLI")) }
        }

        var tools: [String] = []
        if allowFileReading { tools.append("Read") }
        if allowWeb { tools += ["WebSearch", "WebFetch"] }

        var arguments = [
            "-p",
            "--model", model,
            "--effort", effort,
            "--tools", tools.joined(separator: ","),
            "--output-format", "stream-json",
            "--include-partial-messages",
            "--verbose",
        ]
        // Başsız modda izin sorulamaz: `dontAsk` önceden onaylanmamış her şeyi reddeder.
        // Okuma (`Read`) onay listesine bilerek konmaz: onaysız haliyle sadece çalışma klasörünün
        // içini (sohbetin kendi ek klasörü) okuyabilir; listeye girse diskin her yerini okurdu.
        arguments += ["--permission-mode", "dontAsk"]
        if allowWeb {
            arguments += ["--allowedTools", "WebSearch", "WebFetch"]
        }
        if let resumeSessionID {
            arguments += ["--resume", resumeSessionID]
        }

        // Soru stdin'den verilir ("-" ile başlayan sorular bayrak sanılmasın).
        return CLIProcess.stream(
            executable: executable,
            arguments: arguments,
            stdin: prompt,
            workingDirectory: workingDirectory,
            parse: parse
        )
    }

    /// NotchPoint'ten düşen bir sohbetin CLI kaydını siler. Sadece NotchPoint'in çalışma
    /// klasörlerine ait oturumlara bakılır: eski sohbetler `…NotchPoint-AI/`, yeniler kendi
    /// klasörlerinde (`…NotchPoint-AI-attachments-<sohbet>/`). Başka yerlerde açılmış Claude Code
    /// oturumlarına dokunulmaz.
    @concurrent
    static func deleteSession(_ sessionID: String) async {
        let fileManager = FileManager.default
        let projects = fileManager.homeDirectoryForCurrentUser.appending(path: ".claude/projects", directoryHint: .isDirectory)
        guard let folders = try? fileManager.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil) else { return }

        for folder in folders {
            let name = folder.lastPathComponent
            let isShared = name.hasSuffix("NotchPoint-AI")
            let isPerConversation = name.contains("NotchPoint-AI-attachments-")
            guard isShared || isPerConversation else { continue }

            try? fileManager.removeItem(at: folder.appending(path: "\(sessionID).jsonl"))
            try? fileManager.removeItem(at: folder.appending(path: sessionID, directoryHint: .isDirectory))
            // Sohbete özel kayıt klasörü boş kaldıysa o da silinir.
            if isPerConversation, (try? fileManager.contentsOfDirectory(atPath: folder.path(percentEncoded: false)))?.isEmpty == true {
                try? fileManager.removeItem(at: folder)
            }
        }
    }

    /// `stream-json` satırlarından ilgilendiklerimizi seçer.
    private static func parse(_ line: String) -> AIEvent? {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["type"] as? String
        else { return nil }

        switch type {
        case "system":
            guard object["subtype"] as? String == "init", let sessionID = object["session_id"] as? String else { return nil }
            return .started(sessionID: sessionID)

        case "stream_event":
            guard let event = object["event"] as? [String: Any] else { return nil }
            if event["type"] as? String == "content_block_start",
               let block = event["content_block"] as? [String: Any],
               block["type"] as? String == "tool_use" {
                switch block["name"] as? String {
                case "WebSearch": return .status(loc("İnternette arıyor…"))
                case "WebFetch": return .status(loc("Sayfa okuyor…"))
                case "Read": return .status(loc("Dosyayı okuyor…"))
                default: return nil
                }
            }
            guard event["type"] as? String == "content_block_delta",
                  let delta = event["delta"] as? [String: Any]
            else { return nil }
            switch delta["type"] as? String {
            case "text_delta": return (delta["text"] as? String).map(AIEvent.text)
            case "thinking_delta": return .thinking
            default: return nil
            }

        case "result":
            let isError = (object["is_error"] as? Bool) ?? (object["subtype"] as? String != "success")
            return .finished(isError: isError, message: object["result"] as? String)

        default:
            return nil
        }
    }
}
