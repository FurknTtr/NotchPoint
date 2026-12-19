//
//  ClipboardItem.swift
//  NotchPoint
//

import Foundation

/// Pano geçmişindeki tek öğe. İçeriğin kendisi diskte, öğenin klasöründe durur;
/// burada sadece önizleme ve dosya adları tutulur (geçmiş JSON'u küçük kalsın).
nonisolated struct ClipboardItem: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// Sadece düz metin (Markdown dahil) → uzunsa .txt
        case text
        /// Biçimli metin (kalın, başlık, liste, link) → uzunsa .rtf
        case richText
        /// Görselli biçimli metin → uzunsa .rtfd
        case richTextWithImages
        /// Sadece görsel → her zaman .png
        case image
    }

    let id: UUID
    var date: Date
    let kind: Kind
    /// İçeriğin parmak izi (SHA-256). Aynı şey tekrar kopyalanınca yeni öğe eklenmez.
    let contentHash: String
    /// Listede gösterilecek kısa metin (görselde `nil`).
    let previewText: String?
    let wordCount: Int
    let imageCount: Int
    /// Kopyalamanın yapıldığı uygulama (ikon için).
    let sourceBundleID: String?
    /// Saklanan pano biçimleri: tür kimliği → öğe klasöründeki dosya adı.
    /// Geri kopyalarken hepsi panoya konur; biçimlendirme ve görseller korunur.
    let representations: [String: String]
    /// Sürüklenebilir dosya (txt/rtf/rtfd/png). Kısa metinlerde `nil`; görselli metinde her zaman var.
    var exportFileName: String?
    /// Web seçimindeki, alınamayan görsel sayısı (ör. `blob:` adresli Gemini/ChatGPT görselleri).
    var webImageCount: Int? = nil
    /// Görseller 20 MB sınırını aştığı için alınmadı; sadece metin kaydedildi.
    var imagesTooLarge: Bool? = nil
    /// Diskte kapladığı yaklaşık boyut (bayt). Toplam disk sınırı için.
    var byteSize: Int? = nil
    /// İğnelendiği an; `nil`: iğneli değil. İğneliler 50 öğe / 200 MB sınırına sayılmaz, kendiliğinden silinmez.
    var pinnedAt: Date? = nil
    /// İğneliye verilen isim; iğneyle birlikte kalkar.
    var name: String? = nil

    var isPinned: Bool { pinnedAt != nil }
}
