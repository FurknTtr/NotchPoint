//
//  ClipboardEditSession.swift
//  NotchPoint
//

import AppKit

/// Bir kartın düzenleme oturumu: içeriği yükler, kaydederken tüm biçimleri yeniden üretir.
/// Pencere hem "Kaydet" butonundan hem de kapanıştaki "Kaydet" sorusundan bunu kullanır.
@Observable
final class ClipboardEditSession {
    let item: ClipboardItem
    let document = EditorDocument()
    private(set) var isSaving = false

    private let store = ClipboardStore.shared

    init(item: ClipboardItem) {
        self.item = item
        loadContent()
    }

    var hasLockedImages: Bool { item.kind == .richTextWithImages }

    /// Pencere başlığı: metnin ilk kelimeleri.
    var title: String {
        let preview = (item.previewText ?? "").split(whereSeparator: \.isWhitespace).prefix(6).joined(separator: " ")
        return preview.isEmpty ? loc("Düzenle") : loc("Düzenle — \(preview)…")
    }

    // MARK: - Yükleme

    private func loadContent() {
        let fallbackAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14),
        ]
        let plain = store.fullText(for: item) ?? ""

        switch item.kind {
        case .text, .image:
            document.isPlainText = true
            document.initialText = NSAttributedString(string: plain, attributes: fallbackAttributes)

        case .richText:
            document.initialText = richText(fallback: plain, attributes: fallbackAttributes)

        case .richTextWithImages:
            if let rtfd = store.representationData(for: item, type: TypeID.rtfd),
               let string = NSAttributedString(rtfd: rtfd, documentAttributes: nil) {
                document.initialText = string
            } else {
                document.initialText = richText(fallback: plain, attributes: fallbackAttributes)
            }
        }
    }

    /// RTF varsa ondan, yoksa HTML'den (dış kaynaklar temizlenerek; internete gidilmez).
    private func richText(fallback plain: String, attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        if let rtf = store.representationData(for: item, type: TypeID.rtf),
           let string = NSAttributedString(rtf: rtf, documentAttributes: nil) {
            return string
        }
        if let html = store.representationData(for: item, type: TypeID.html),
           let string = try? NSAttributedString(
               data: HTMLSanitizer.removingExternalResources(from: html),
               options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue],
               documentAttributes: nil
           ) {
            return string
        }
        return NSAttributedString(string: plain, attributes: attributes)
    }

    // MARK: - Kaydetme

    /// Kartın üzerine yazar, en üste çıkarır ve panoya kopyalar.
    func save() async {
        guard !isSaving else { return }
        isSaving = true
        await store.saveEdit(of: item, data: editedData())
        document.isDirty = false
        isSaving = false
    }

    private func editedData() -> [String: Data] {
        let edited = document.currentText
        let fullRange = NSRange(location: 0, length: edited.length)
        let plain = edited.string.replacingOccurrences(of: "\u{FFFC}", with: "")

        // Metinle ilgisi olmayan biçimler (ör. ayrı gelen görsel, link) aynen korunur.
        var data: [String: Data] = [:]
        for type in [TypeID.png, NSPasteboard.PasteboardType.URL.rawValue] {
            if let value = store.representationData(for: item, type: type) { data[type] = value }
        }
        data[TypeID.string] = Data(plain.utf8)

        switch item.kind {
        case .text, .image:
            break
        case .richText:
            data[TypeID.rtf] = try? edited.data(from: fullRange, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
            data[TypeID.html] = try? edited.data(from: fullRange, documentAttributes: [.documentType: NSAttributedString.DocumentType.html])
        case .richTextWithImages:
            // Görseller RTFD'de; görselleri gömülü HTML kaydederken yeniden üretilir.
            data[TypeID.rtfd] = edited.rtfd(from: fullRange, documentAttributes: [:])
            data[TypeID.rtf] = try? edited.data(from: fullRange, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        }
        return data
    }
}
