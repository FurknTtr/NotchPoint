//
//  ClipboardCard.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Pano geçmişindeki tek kart: üstte kaynak uygulama + zaman (isim verilmişse isim) + rozetler + iğne,
/// altında metin önizlemesi veya görsel.
struct ClipboardCard: View {
    let item: ClipboardItem
    let exportURL: URL?
    let isJustCopied: Bool
    /// Seçim modunda köşede seçim işareti durur, iğne sadece gösterilir (basılmaz).
    let isSelecting: Bool
    let isNaming: Bool
    let onName: () -> Void
    let onNamed: () -> Void
    let onPin: () -> Void
    let onPreview: () -> Void

    static let height: CGFloat = 96

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(8)
        .frame(height: Self.height)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(.white.opacity(isHovered ? 0.11 : 0.06))
        )
        .overlay {
            if isJustCopied {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.black.opacity(0.55))
                    .overlay(
                        Label(loc("Kopyalandı"), systemImage: "checkmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.green)
                    )
                    .transition(.opacity)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onHover { isHovered = $0 }
    }

    // MARK: - Parçalar

    private var header: some View {
        HStack(spacing: 5) {
            Image(nsImage: AppIconCache.icon(for: item.sourceBundleID))
                .resizable()
                .frame(width: 14, height: 14)

            if isNaming {
                ClipboardNameField(item: item, onFinish: onNamed)
            } else if let name = item.name {
                Text(verbatim: name)
                    .fontWeight(.medium)
                    .foregroundStyle(ClipboardPinControls.nameColor)
                    .lineLimit(1)
            } else {
                Text(item.date, format: .relative(presentation: .named))
                    .foregroundStyle(.white.opacity(0.4))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if item.kind == .richTextWithImages {
                Label("\(item.imageCount)", systemImage: "photo")
                    .foregroundStyle(.white.opacity(0.55))
            }

            if let webImageCount = item.webImageCount, webImageCount > 0 {
                Label("\(webImageCount)", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange.opacity(0.8))
                    .help(loc("\(webImageCount) görsel alınamadı. Bu görseller sadece tarayıcının içinde duruyor (Gemini ve ChatGPT görselleri gibi), dışarıdan indirilemez. Görsele sağ tıklayıp \"Görseli Kopyala\" dersen ayrıca kaydedilir."))
            }

            if item.imagesTooLarge == true {
                Image(systemName: "photo.badge.exclamationmark")
                    .foregroundStyle(.orange.opacity(0.8))
                    .help(loc("Görseller çok büyük olduğu için kaydedilmedi (kopyalama başına 20 MB sınırı). Metin kaydedildi; görsellerin yerinde \"\(HTMLSanitizer.imagePlaceholder)\" işareti var."))
            }

            // Sürüklenebilir dosyası olanlar: dosya türü rozeti.
            if let ext = item.exportFileName.map({ URL(filePath: $0).pathExtension }), !ext.isEmpty, item.kind != .image {
                Text(".\(ext)")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(.white.opacity(0.12)))
                    .foregroundStyle(.white.opacity(0.75))
                    .help(loc("Dosya olarak sürüklenebilir"))
            }

            if isSelecting {
                // Köşe seçim işaretinin; iğneli olan yine belli olsun.
                if item.isPinned { ClipboardPinControls.pinMark }
                Color.clear.frame(width: 16, height: 14)
            } else {
                if hidesContent { previewButton }
                ClipboardPinControls(item: item, isCardHovered: isHovered, onName: onName, onPin: onPin)
            }
        }
        .font(.system(size: 10))
        .labelStyle(.titleAndIcon)
    }

    /// Kartta tamamı görünmüyor olabilir: görseller ve dört satıra sığmayan metinler.
    private var hidesContent: Bool {
        if item.kind == .image || item.kind == .richTextWithImages { return true }
        let text = item.previewText ?? ""
        return text.count > 120 || text.split(separator: "\n", omittingEmptySubsequences: false).count > 4
    }

    private var previewButton: some View {
        // Tıklama alanı simgeden büyük (küçük alanda biraz ıskalayınca tıklama karta düşüp kopyalıyordu); eksi dolgu
        // yerleşimi değiştirmez. Sağa az taşar: hemen yanında iğne var.
        Button(action: onPreview) {
            Image(systemName: "eye")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 18, height: 14)
                .padding(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(EdgeInsets(top: -6, leading: -6, bottom: -6, trailing: -2))
        .help("Quick Look")
        .opacity(isHovered ? 1 : 0)
    }

    @ViewBuilder
    private var content: some View {
        if item.kind == .image, let exportURL {
            // Görsel boyutu belirlemez, sadece kartın alanını doldurur: "doldur" modunda resim
            // alanından büyük bir boyut istiyor, uzun/ince görsellerde (ör. ekran şeridi) kartı
            // büyütüp dışına taşıyordu. Katman (overlay) yerleşimi etkilemez, kenardan kırpılır.
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { ClipboardThumbnail(url: exportURL) }
                .clipShape(RoundedRectangle(cornerRadius: 6))
        } else {
            Text(item.previewText ?? "")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(4)
                .truncationMode(.tail)
        }
    }
}

/// Pano görselinin küçük resmi (Dosyalar sekmesiyle aynı önbelleği kullanır).
struct ClipboardThumbnail: View {
    let url: URL
    var contentMode: ContentMode = .fill
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
        .task(id: url) {
            let file = await Task.detached { FileItem(url: url) }.value
            guard let file else { return }
            image = await ThumbnailLoader.shared.thumbnail(for: file, size: CGSize(width: 240, height: 240))
        }
    }
}

/// Kaynak uygulama ikonları (her kartta sistemden yeniden istenmesin).
enum AppIconCache {
    private static let cache = NSCache<NSString, NSImage>()
    private static let fallback = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil) ?? NSImage()

    static func icon(for bundleID: String?) -> NSImage {
        guard let bundleID else { return fallback }
        if let cached = cache.object(forKey: bundleID as NSString) { return cached }
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return fallback }
        let icon = NSWorkspace.shared.icon(forFile: appURL.path(percentEncoded: false))
        cache.setObject(icon, forKey: bundleID as NSString)
        return icon
    }
}
