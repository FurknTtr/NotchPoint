//
//  DeskArchive.swift
//  NotchPoint
//

import Foundation

/// Desk'teki dosyaları tek zip yapar. Asıl dosyalara dokunulmaz: geçici bir klasöre kopyalanıp (APFS'te anında,
/// yer kaplamaz) sistemin `bsdtar` aracıyla sıkıştırılır. `ditto` ve `zip` dosya adlarının UTF-8 olduğunu zip'e
/// yazmıyor, Türkçe adlar Windows'ta bozuk çıkardı.
nonisolated enum DeskArchive {
    struct Failure: Error {}

    /// Zip'i `folder` içinde oluşturur ("Okul.zip", varsa "Okul 2.zip") ve adresini döner.
    @concurrent
    static func make(named name: String, from urls: [URL], in folder: URL) async throws -> URL {
        let manager = FileManager.default
        let staging = manager.temporaryDirectory.appending(path: "NotchPoint-\(UUID())", directoryHint: .isDirectory)
        try manager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: staging) }

        // Farklı klasörlerden aynı adlı dosyalar gelebilir: ikincisi "ad 2.pdf" olur.
        var names: [String] = []
        for url in urls {
            let copy = freeURL(url.lastPathComponent, in: staging)
            try manager.copyItem(at: url, to: copy)
            names.append(copy.lastPathComponent)
        }

        // Önce geçici yerde hazırlanır; yarım kalan zip İndirilenler'de görünmesin.
        let draft = manager.temporaryDirectory.appending(path: "NotchPoint-\(UUID()).zip")
        defer { try? manager.removeItem(at: draft) }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/bsdtar")
        // Mac'e özel ek bilgiler (`__MACOSX`) konmaz: zip başka sistemlere de gönderiliyor.
        process.arguments = [
            "--no-xattrs", "--no-mac-metadata", "--no-acls", "--no-fflags", "--format", "zip",
            "-cf", draft.path(percentEncoded: false), "-C", staging.path(percentEncoded: false), "--",
        ] + names
        process.environment = ["LC_ALL": "en_US.UTF-8"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure() }

        let safeName = name.replacing("/", with: "-").replacing(":", with: "-")
        let target = freeURL("\(safeName).zip", in: folder)
        try manager.moveItem(at: draft, to: target)
        return target
    }

    /// Klasörde aynı adda dosya varsa sonuna sayı ekler.
    private static func freeURL(_ name: String, in folder: URL) -> URL {
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var url = folder.appending(path: name), number = 2
        while FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            url = folder.appending(path: ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)")
            number += 1
        }
        return url
    }
}
