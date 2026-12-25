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
    /// İmlecin üstünde durduğu uyarı; kısa bir beklemeden sonra açıklaması kartın üstünde açılır.
    @State private var hoveredWarning: CardWarning?
    @State private var shownWarning: CardWarning?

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
        // Uyarının tam açıklaması: sistemin ipucu (`.help`) 1–2 sn bekletiyordu, `quickHint` gibi 0,3 sn sonra çıkar.
        // Tek satırlık ipucuna sığmadığı için kartın üstünü kaplar; kartın içinde kalır, komşu kartların altına girmez.
        .overlay {
            if let shownWarning {
                warningDetail(shownWarning)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.12), value: shownWarning)
        .task(id: hoveredWarning) {
            guard let hoveredWarning else {
                shownWarning = nil
                return
            }
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { shownWarning = hoveredWarning }
        }
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onHover { isHovered = $0 }
    }

    private var warnings: [CardWarning] {
        var warnings: [CardWarning] = []
        if let count = item.webImageCount, count > 0 { warnings.append(.webImages(count)) }
        if item.imagesTooLarge == true { warnings.append(.tooLarge) }
        return warnings
    }

    private func warningDetail(_ warning: CardWarning) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(warning.short, systemImage: warning.symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.orange)
            Text(warning.detail)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .minimumScaleFactor(0.8)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.2)))
    }

    // MARK: - Parçalar

    private var header: some View {
        HStack(spacing: 5) {
            Image(nsImage: AppIconCache.icon(for: item.sourceBundleID))
                .resizable()
                .frame(width: 14, height: 14)

            // İsim ve tarih yer kavgasında önce gelir: uyarı simgesiyle iki harfine kadar kısalır, sonra bunlar kısalır.
            Group {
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
            }
            .layoutPriority(1)

            Spacer(minLength: 4)

            if item.kind == .richTextWithImages {
                Label("\(item.imageCount)", systemImage: "photo")
                    .foregroundStyle(.white.opacity(0.55))
            }

            ForEach(warnings, id: \.self) { warning in
                Label(warning.short, systemImage: warning.symbol)
                    .foregroundStyle(.orange.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    // En kısa hâli: simge + iki harf ("⚠ 3 g…"); imleç gelince tamamı açılır.
                    .frame(minWidth: CardWarning.minWidth, alignment: .leading)
                    .onHover { hoveredWarning = $0 ? warning : (hoveredWarning == warning ? nil : hoveredWarning) }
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

/// Pano kartının üst satırındaki uyarı: simge + kısa yazı, imleçle tam açıklama.
enum CardWarning: Hashable {
    /// Tarayıcıdan kopyalanan görsellerin bir kısmı alınamadı.
    case webImages(Int)
    /// Kopyalamanın görselleri 20 MB'ı geçti, sadece metin kaydedildi.
    case tooLarge

    /// Kartın üst satırı dolunca uyarının kısalabileceği en dar hâl: simge + iki harf ve üç nokta.
    static let minWidth: CGFloat = 38

    var symbol: String {
        switch self {
        case .webImages: "exclamationmark.triangle"
        case .tooLarge: "photo.badge.exclamationmark"
        }
    }

    var short: String {
        switch self {
        case .webImages(let count): loc("\(count) görsel alınamadı")
        case .tooLarge: loc("Görseller çok büyük")
        }
    }

    var detail: String {
        switch self {
        case .webImages(let count):
            loc("\(count) görsel alınamadı. Bu görseller sadece tarayıcının içinde duruyor (Gemini ve ChatGPT görselleri gibi), dışarıdan indirilemez. Görsele sağ tıklayıp \"Görseli Kopyala\" dersen ayrıca kaydedilir.")
        case .tooLarge:
            loc("Görseller çok büyük olduğu için kaydedilmedi (kopyalama başına 20 MB sınırı). Metin kaydedildi; görsellerin yerinde \"\(HTMLSanitizer.imagePlaceholder)\" işareti var.")
        }
    }
}
