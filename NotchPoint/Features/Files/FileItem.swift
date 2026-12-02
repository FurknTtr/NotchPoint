//
//  FileItem.swift
//  NotchPoint
//

import Foundation

/// Klasördeki tek bir dosya veya alt klasör.
nonisolated struct FileItem: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    /// Gerçek klasör mü? Paketler (.app, .pages vb.) dosya gibi davranır.
    let isDirectory: Bool
    /// Sıralama için: klasöre eklenme tarihi, yoksa oluşturma/değiştirme tarihi.
    let date: Date

    var id: URL { url }

    /// Yarım kalmış indirmeler gösterilmez.
    static let ignoredExtensions: Set<String> = ["crdownload", "download", "part"]

    static let resourceKeys: [URLResourceKey] = [
        .isDirectoryKey, .isPackageKey, .localizedNameKey,
        .addedToDirectoryDateKey, .creationDateKey, .contentModificationDateKey,
    ]

    init?(url: URL) {
        guard !Self.ignoredExtensions.contains(url.pathExtension.lowercased()) else { return nil }
        guard let values = try? url.resourceValues(forKeys: Set(Self.resourceKeys)) else { return nil }

        self.url = url
        name = values.localizedName ?? url.lastPathComponent
        isDirectory = (values.isDirectory ?? false) && !(values.isPackage ?? false)
        date = values.addedToDirectoryDate
            ?? values.creationDate
            ?? values.contentModificationDate
            ?? .distantPast
    }
}
