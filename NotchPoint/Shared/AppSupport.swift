//
//  AppSupport.swift
//  NotchPoint
//

import Foundation

/// `~/Library/Application Support/NotchPoint/` — ayarlar ve geçmiş burada JSON olarak tutulur.
nonisolated enum AppSupport {
    static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = base.appending(path: "NotchPoint", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()
}

extension URL {
    /// Sondaki "/" olmadan, standartlaştırılmış dosya yolu. URL karşılaştırmaları için.
    nonisolated var normalizedPath: String {
        let path = standardizedFileURL.path(percentEncoded: false)
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
