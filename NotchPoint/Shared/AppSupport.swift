//
//  AppSupport.swift
//  NotchPoint
//

import Foundation

/// `~/Library/Application Support/NotchPoint/` — ayarlar ve geçmiş burada JSON olarak tutulur.
///
/// Uygulama başka bir kimlikle derlenmişse (ör. ilk kullanımı denemek için `com.furkn.NotchPoint.firstrun`) kendi
/// klasörünü kullanır (`NotchPoint-firstrun`): gerçek kurulumun ayarlarına ve geçmişine dokunmaz, yeni kullanıcı gibi açılır.
nonisolated enum AppSupport {
    static let mainBundleID = "com.furkn.NotchPoint"

    static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let bundleID = Bundle.main.bundleIdentifier ?? mainBundleID
        let name = bundleID == mainBundleID ? "NotchPoint" : "NotchPoint-" + bundleID.replacingOccurrences(of: mainBundleID + ".", with: "")
        let directory = base.appending(path: name, directoryHint: .isDirectory)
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
