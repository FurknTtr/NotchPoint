//
//  ThumbnailLoader.swift
//  NotchPoint
//

import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// `QLThumbnailGenerator` ile küçük resim üretir ve bellekte önbelleğe alır.
///
/// Bellek: küçük resimler RAM'de tutulur. Önbelleğin hem adet hem de bayt sınırı var;
/// sınır dolunca en az kullanılanlar atılır. Sistem bellek sıkıntısındayken NSCache
/// kendiliğinden de boşaltır.
final class ThumbnailLoader {
    static let shared = ThumbnailLoader()

    private let thumbnails = NSCache<NSString, NSImage>()
    /// Küçük resim gelene kadar gösterilen sistem ikonları (her çizimde sistemden istenmesin).
    private let icons = NSCache<NSString, NSImage>()

    /// ~32 MB: 46pt hücre küçük resmi @2x ≈ 135 KB → yaklaşık 240 hücre.
    private let thumbnailByteLimit = 32 * 1024 * 1024

    private init() {
        thumbnails.countLimit = 500
        thumbnails.totalCostLimit = thumbnailByteLimit
        icons.countLimit = 300
    }

    /// Önbellekte varsa anında döner (disk/QL işi yok). Hücre ilk çizilirken
    /// ikon → küçük resim titremesini önlemek için kullanılır.
    func cachedThumbnail(for item: FileItem, size: CGSize) -> NSImage? {
        thumbnails.object(forKey: cacheKey(for: item, size: size))
    }

    /// Klasörlerde Quick Look'a hiç gidilmez, sistem ikonu yeter: Quick Look klasörün içine baktığı için korumalı
    /// klasörlerde (Masaüstü, Belgeler, OneDrive…) kullanıcı tıklamadan izin penceresi açıyordu (ölçüldü, 2026-12-21;
    /// ikon ve klasör bilgisi izin istemiyor).
    func thumbnail(for item: FileItem, size: CGSize) async -> NSImage? {
        guard !item.isDirectory, !item.isSymbolicLink else { return nil }
        let key = cacheKey(for: item, size: size)
        if let cached = thumbnails.object(forKey: key) { return cached }

        let request = QLThumbnailGenerator.Request(
            fileAt: item.url,
            size: size,
            scale: NSScreen.main?.backingScaleFactor ?? 2,
            representationTypes: .all
        )
        guard let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else {
            return nil
        }

        let image = representation.nsImage
        // Maliyet = görselin piksel verisinin bayt cinsinden boyutu.
        let cgImage = representation.cgImage
        thumbnails.setObject(image, forKey: key, cost: cgImage.bytesPerRow * cgImage.height)
        return image
    }

    /// Dosyanın sistem ikonu (önbellekli).
    func icon(for item: FileItem) -> NSImage {
        let key = item.url.normalizedPath as NSString
        if let cached = icons.object(forKey: key) { return cached }
        // Kısayolun kendi ikonu bile hedefe bakmayı gerektirebilir; genel kısayol ikonu yeter.
        let icon = item.isSymbolicLink
            ? NSWorkspace.shared.icon(for: .symbolicLink)
            : NSWorkspace.shared.icon(forFile: item.url.path(percentEncoded: false))
        icons.setObject(icon, forKey: key)
        return icon
    }

    /// Dosya değişirse tarihi de değişir; eski küçük resim kullanılmaz.
    private func cacheKey(for item: FileItem, size: CGSize) -> NSString {
        "\(item.url.normalizedPath)|\(item.date.timeIntervalSince1970)|\(Int(size.width))" as NSString
    }
}
