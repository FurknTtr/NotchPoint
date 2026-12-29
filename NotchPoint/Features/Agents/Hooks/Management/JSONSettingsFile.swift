//
//  JSONSettingsFile.swift
//  NotchPoint
//

import Foundation

/// Bir ajanın ev klasöründeki JSON ayar dosyası. Üç ajanın dosyası da buradan okunup yazılır: okunamayan dosyaya
/// dokunulmaz, bağlantı bozulmaz, dosyanın izinleri korunur.
struct JSONSettingsFile {
    struct UnreadableError: LocalizedError {
        let path: String
        var errorDescription: String? { loc("\(path) okunamadı; dosyaya dokunulmadı.") }
    }

    /// Ev klasörüne göre yer (".claude/settings.json").
    let relativePath: String

    /// Ayar dosyası başka yere bağlanmış olabilir (dotfiles); bağlantının kendisi değil, gösterdiği dosya yazılır.
    private var url: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: relativePath).resolvingSymlinksInPath()
    }

    var unreadable: UnreadableError { UnreadableError(path: "~/" + relativePath) }

    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Dosya yoksa ya da boşsa boş döner.
    func read() throws -> [String: Any] {
        guard exists else { return [:] }
        let data = try Data(contentsOf: url)
        if data.isEmpty { return [:] }
        guard let settings = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw unreadable }
        return settings
    }

    func write(_ settings: [String: Any]) throws {
        let manager = FileManager.default
        let permissions = (try? manager.attributesOfItem(atPath: url.path))?[.posixPermissions]
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: .atomic)
        if let permissions { try? manager.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path) }
    }

    func remove() throws {
        try FileManager.default.removeItem(at: url)
    }
}
