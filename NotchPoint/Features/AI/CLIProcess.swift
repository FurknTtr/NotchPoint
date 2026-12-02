//
//  CLIProcess.swift
//  NotchPoint
//

import Foundation

/// AI CLI'larından gelen olaylar (sağlayıcıdan bağımsız).
nonisolated enum AIEvent: Sendable {
    /// Oturum başladı; sonraki sorular bu kimlikle aynı sohbete devam eder.
    case started(sessionID: String)
    /// Cevaptan yeni bir parça (kelime kelime akış).
    case text(String)
    /// Model düşünüyor (cevaptan önce).
    case thinking
    /// Ara durum bilgisi (ör. ajan bir araç kullanıyor).
    case status(String)
    /// Tur bitti. Başarılıysa `message` tam cevap olabilir (akış gelmediyse kullanılır).
    case finished(isError: Bool, message: String?)
}

nonisolated enum CLIError: LocalizedError {
    case notFound(String)
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notFound(let name):
            "\(name) bulunamadı. Terminal'de komutun çalıştığından emin ol."
        case .failed(let message):
            message.isEmpty ? "CLI hata verdi." : message
        }
    }
}

/// Bir CLI'yı çalıştırır, çıktısını satır satır okuyup olaya çevirir.
/// Akış iptal edilirse süreç sonlandırılır.
nonisolated enum CLIProcess {
    static func stream(
        executable: URL,
        arguments: [String],
        stdin: String?,
        workingDirectory: URL,
        parse: @escaping @Sendable (String) -> AIEvent?
    ) -> AsyncThrowingStream<AIEvent, Error> {
        AsyncThrowingStream { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.currentDirectoryURL = workingDirectory

            // Uygulamalar kabuk PATH'ini görmez; CLI'ların ihtiyaç duyabileceği yerler eklenir.
            var environment = ProcessInfo.processInfo.environment
            let extraPaths = [executable.deletingLastPathComponent().path(percentEncoded: false), "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
            environment["PATH"] = (extraPaths + [environment["PATH"] ?? ""]).joined(separator: ":")
            process.environment = environment

            let input = Pipe()
            let output = Pipe()
            let errorOutput = Pipe()
            process.standardInput = input
            process.standardOutput = output
            process.standardError = errorOutput

            continuation.onTermination = { _ in
                if process.isRunning { process.terminate() }
            }

            do {
                try process.run()
            } catch {
                continuation.finish(throwing: error)
                return
            }

            if let stdin {
                input.fileHandleForWriting.write(Data(stdin.utf8))
            }
            try? input.fileHandleForWriting.close()

            // Hata çıktısı ayrı okunur; dolarsa süreç tıkanmasın.
            let errorTask = Task { () -> String in
                var collected = ""
                for try await line in errorOutput.fileHandleForReading.bytes.lines {
                    collected += line + "\n"
                }
                return collected
            }

            Task {
                do {
                    for try await line in output.fileHandleForReading.bytes.lines {
                        if let event = parse(line) {
                            continuation.yield(event)
                        }
                    }
                    process.waitUntilExit()
                    let stderrText = (try? await errorTask.value) ?? ""
                    if process.terminationStatus != 0, process.terminationReason != .uncaughtSignal {
                        continuation.finish(throwing: CLIError.failed(stderrText.trimmingCharacters(in: .whitespacesAndNewlines)))
                    } else {
                        continuation.finish()
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    /// Kısa komutlar için (ör. model listesi): çıktının tamamını döner.
    @concurrent
    static func run(executable: URL, arguments: [String]) async -> String? {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }
}
