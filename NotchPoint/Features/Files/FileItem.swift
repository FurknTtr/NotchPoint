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
    /// Kısayol (symlink): hedefine liste gösterilirken hiç gidilmez (küçük resim, ikon yok). Hedef korumalı bir yer
    /// olabilir (ör. ev klasöründeki `OneDrive` → `~/Library/CloudStorage/…`); kullanıcı tıklamadan izin sorulmasın.
    /// Tıklanınca çözülür (`resolvedDirectory`).
    let isSymbolicLink: Bool
    /// Sıralama için: klasöre eklenme tarihi, yoksa oluşturma/değiştirme tarihi.
    let date: Date

    var id: URL { url }

    /// Yarım kalmış indirmeler gösterilmez.
    static let ignoredExtensions: Set<String> = ["crdownload", "download", "part"]

    static let resourceKeys: [URLResourceKey] = [
        .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .localizedNameKey,
        .addedToDirectoryDateKey, .creationDateKey, .contentModificationDateKey,
    ]

    init?(url: URL) {
        guard !Self.ignoredExtensions.contains(url.pathExtension.lowercased()) else { return nil }
        guard let values = try? url.resourceValues(forKeys: Set(Self.resourceKeys)) else { return nil }

        self.url = url
        name = values.localizedName ?? url.lastPathComponent
        isSymbolicLink = values.isSymbolicLink ?? false
        isDirectory = !isSymbolicLink && (values.isDirectory ?? false) && !(values.isPackage ?? false)
        date = values.addedToDirectoryDate
            ?? values.creationDate
            ?? values.contentModificationDate
            ?? .distantPast
    }

    /// Kısayol bir klasörü gösteriyorsa o klasör (tıklanınca; burada hedefe gidilir, korumalıysa izin o an sorulur).
    func resolvedDirectory() -> URL? {
        guard isSymbolicLink else { return isDirectory ? url : nil }
        let target = url.resolvingSymlinksInPath()
        let values = try? target.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return (values?.isDirectory ?? false) && !(values?.isPackage ?? false) ? target : nil
    }
}
