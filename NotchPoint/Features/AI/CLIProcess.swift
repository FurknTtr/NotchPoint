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
    case failed(String, exitCode: Int32)

    var errorDescription: String? {
        switch self {
        case .notFound(let name):
            loc("\(name) bulunamadı. Terminal'de komutun çalıştığından emin ol.")
        case .failed(let message, let exitCode):
            message.isEmpty ? loc("CLI hata verdi (çıkış kodu \(exitCode)), açıklama vermedi.") : message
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
            let stderrData = ErrorCollector()
            let errorGroup = DispatchGroup()
            errorGroup.enter()
            DispatchQueue.global(qos: .utility).async {
                stderrData.data = errorOutput.fileHandleForReading.readDataToEndOfFile()
                errorGroup.leave()
            }

            // Çıktı kendi GCD iş parçacığında, beklemeden okunur. Okuma geride kalınca boru
            // tamponu (64 KB) doluyordu; CLI bitip kapanırken okunmamış kısım kayboluyor,
            // cevap yarıda kesiliyordu.
            DispatchQueue.global(qos: .userInitiated).async {
                let handle = output.fileHandleForReading
                var buffer = Data()
                func emitLines() {
                    while let newline = buffer.firstIndex(of: 0x0A) {
                        let lineData = buffer[buffer.startIndex..<newline]
                        buffer.removeSubrange(buffer.startIndex...newline)
                        if let line = String(data: lineData, encoding: .utf8), let event = parse(line) {
                            continuation.yield(event)
                        }
                    }
                }
                while true {
                    let chunk = handle.availableData
                    if chunk.isEmpty { break }
                    buffer.append(chunk)
                    emitLines()
                }
                buffer.append(0x0A)
                emitLines()

                process.waitUntilExit()
                errorGroup.wait()
                let stderrText = String(data: stderrData.data, encoding: .utf8) ?? ""
                if process.terminationStatus != 0, process.terminationReason != .uncaughtSignal {
                    continuation.finish(throwing: CLIError.failed(
                        stderrText.trimmingCharacters(in: .whitespacesAndNewlines),
                        exitCode: process.terminationStatus
                    ))
                } else {
                    continuation.finish()
                }
            }
        }
    }

    /// Hata çıktısını okuma kuyruğundan bitiş kuyruğuna taşır (`DispatchGroup` sırayı garanti eder).
    private final class ErrorCollector: @unchecked Sendable {
        var data = Data()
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
