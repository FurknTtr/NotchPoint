//
//  AntigravityCLI.swift
//  NotchPoint
//

import Foundation

/// Google Antigravity CLI'sı (`agy`) ile Gemini. Kullanıcının kendi girişini kullanır.
///
/// Claude CLI'dan farklar (ölçüldü, 2026-12-01):
/// - Araçları tamamen kapatan bir seçenek yok; `--sandbox` ve boş klasörle sınırlanır.
///   `--mode plan` kullanılmaz: basit soruyu bile iş sanıp plan dosyası yazıyor (~26 sn).
/// - Her soruya kendi ajan talimatlarını ekliyor: ~10.200 girdi token'ı, ilk kelime ~6 sn.
/// - Düşünme seviyesi model adının içinde (ör. `gemini-4-carbon-low`); liste CLI'dan gelir.
///
/// Kaldırmak için: bu dosyayı ve `GeminiModelList`'i sil, `AIProvider` içindeki `gemini` satırlarını ve
/// `AppSettings.aiGeminiModel`'i çıkar.
nonisolated enum AntigravityCLI {
    static let defaultModel = "gemini-4-carbon-low"

    static func locate() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
        return [
            "\(home)/.local/bin/agy",
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy",
        ]
        .first { FileManager.default.isExecutableFile(atPath: $0) }
        .map { URL(filePath: $0) }
    }

    /// `agy models` çıktısı: her satır "kimlik<TAB>ad". Yavaş (~2,5 sn); görünümler `GeminiModelList`'i kullanır.
    static func models() async -> [AIModelOption] {
        guard let executable = locate(),
              let output = await CLIProcess.run(executable: executable, arguments: ["models"])
        else { return [] }

        return output
            .split(separator: "\n")
            .compactMap { line in
                let parts = line.split(separator: "\t", maxSplits: 1)
                guard parts.count == 2 else { return nil }
                return AIModelOption(id: String(parts[0]), title: String(parts[1]))
            }
    }

    static func ask(
        _ prompt: String,
        model: String,
        resumeConversationID: String?,
        workingDirectory: URL
    ) -> AsyncThrowingStream<AIEvent, Error> {
        guard let executable = locate() else {
            return AsyncThrowingStream { $0.finish(throwing: CLIError.notFound("Antigravity CLI (agy)")) }
        }

        var arguments = ["--model", model, "--sandbox", "--output-format", "stream-json"]
        if let resumeConversationID {
            arguments += ["--conversation", resumeConversationID]
        }
        // agy soruyu bayrağa bitişik ister (--print=...); ayrı argüman olursa sonraki bayrağı soru sanıyor.
        arguments.append("--print=\(prompt)")

        return CLIProcess.stream(
            executable: executable,
            arguments: arguments,
            stdin: nil,
            workingDirectory: workingDirectory,
            parse: parse
        )
    }

    /// NotchPoint'ten düşen bir sohbetin CLI kaydını siler: `agy`'nin kendi silme komutu
    /// ve geride kalan çalışma klasörü (`~/.gemini/antigravity-cli/brain/<kimlik>`).
    static func deleteConversation(_ conversationID: String) async {
        guard let executable = locate() else { return }
        _ = await CLIProcess.run(executable: executable, arguments: ["conversations", "clean", "--yes", conversationID])

        let brain = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: ".gemini/antigravity-cli/brain/\(conversationID)", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: brain)
    }

    private static func parse(_ line: String) -> AIEvent? {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = object["event"] as? String
        else { return nil }

        switch event {
        case "init":
            return (object["conversation_id"] as? String).map { .started(sessionID: $0) }

        case "step_update":
            guard let step = object["step_update"] as? [String: Any] else { return nil }
            if step["step_type"] as? String == "agent_response", let text = step["text_delta"] as? String {
                return .text(text)
            }
            if step["step_type"] as? String == "tool", step["state"] as? String == "ACTIVE",
               let tool = step["tool_name"] as? String {
                return .status(loc("Araç kullanıyor: \(tool)"))
            }
            return nil

        case "result":
            guard let result = object["result"] as? [String: Any] else { return nil }
            let succeeded = result["status"] as? String == "SUCCESS"
            let message = (result["response"] as? String) ?? (result["error"] as? String) ?? (result["status"] as? String)
            return .finished(isError: !succeeded, message: message)

        default:
            return nil
        }
    }
}
