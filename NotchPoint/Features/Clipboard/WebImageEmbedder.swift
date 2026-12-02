//
//  WebImageEmbedder.swift
//  NotchPoint
//

import AppKit

/// Tarayıcıdan kopyalanan seçimlerde görseller panoya konmaz; HTML'de sadece adresleri olur.
/// Bu tip, alınabilen görselleri indirip:
/// - HTML'e `data:` adresi olarak gömer (geri yapıştırınca görseller gelsin),
/// - metin + görsellerden bir RTFD üretir (dosya olarak sürüklenebilsin).
///
/// Alınabilenler: `https://` adresleri ve zaten gömülü `data:` görseller.
/// Alınamayanlar: `blob:` (sadece o tarayıcı sekmesinin belleğinde yaşar — Gemini/ChatGPT
/// görselleri böyle), `http://` (güvensiz bağlantı) ve göreli adresler.
nonisolated enum WebImageEmbedder {
    struct Result: Sendable {
        /// Görselleri gömülü HTML.
        let html: Data
        /// Metin + görseller (düz RTFD verisi).
        let flatRTFD: Data?
        let embeddedCount: Int
        let failedCount: Int
    }

    private static let maxImages = 10
    private static let maxTotalBytes = 15 * 1024 * 1024
    private static let timeout: TimeInterval = 6

    /// HTML'de hiç `<img>` yoksa `nil`.
    static func embed(html: Data) async -> Result? {
        guard let source = String(data: html, encoding: .utf8) else { return nil }
        let tags = source.matches(of: /<img\b[^>]*>/.ignoresCase())
        guard !tags.isEmpty else { return nil }

        // Görselleri sırayla al (en fazla 10, toplam 15 MB).
        var images: [Int: WebSafeImage] = [:]
        var totalBytes = 0
        for (index, match) in tags.prefix(maxImages).enumerated() {
            guard let src = srcValue(in: String(source[match.range])),
                  let image = await loadImage(from: src),
                  totalBytes + image.data.count <= maxTotalBytes
            else { continue }
            totalBytes += image.data.count
            images[index] = image
        }
        let failedCount = tags.count - images.count
        guard !images.isEmpty else {
            return Result(html: html, flatRTFD: nil, embeddedCount: 0, failedCount: failedCount)
        }

        // HTML'i ve RTFD'yi aynı geçişte kur: metin parçaları + görseller, orijinal sırayla.
        var newHTML = ""
        let document = NSMutableAttributedString()
        let textAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13)]
        var cursor = source.startIndex

        for (index, match) in tags.enumerated() {
            let before = String(source[cursor..<match.range.lowerBound])
            newHTML += before
            document.append(NSAttributedString(string: plainText(fromHTML: before), attributes: textAttributes))

            let tag = String(source[match.range])
            if let image = images[index], let src = srcValue(in: tag) {
                newHTML += tag.replacingOccurrences(of: src, with: image.dataURI)
                document.append(attachment(image, index: index))
            } else {
                newHTML += tag
                // Alınamayan görselin yerinde "burada görsel vardı" işareti kalsın.
                document.append(NSAttributedString(string: HTMLSanitizer.failedImagePlaceholder, attributes: textAttributes))
            }
            cursor = match.range.upperBound
        }
        let rest = String(source[cursor...])
        newHTML += rest
        document.append(NSAttributedString(string: plainText(fromHTML: rest), attributes: textAttributes))

        let flatRTFD = document.rtfd(from: NSRange(location: 0, length: document.length), documentAttributes: [:])
        return Result(html: Data(newHTML.utf8), flatRTFD: flatRTFD, embeddedCount: images.count, failedCount: failedCount)
    }

    // MARK: - Görsel alma

    /// Görseli alır ve orijinal biçiminde tutar (JPEG, JPEG olarak kalır; bkz. `WebSafeImage`).
    private static func loadImage(from src: String) async -> WebSafeImage? {
        let raw: Data?
        if src.hasPrefix("data:image/") {
            raw = src.split(separator: ",", maxSplits: 1).last.flatMap { Data(base64Encoded: String($0)) }
        } else if src.hasPrefix("https://"), let url = URL(string: src) {
            let request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: timeout)
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200
            else { return nil }
            raw = data
        } else {
            // blob:, http:, göreli adres → alınamaz
            return nil
        }
        return raw.flatMap(WebSafeImage.init)
    }

    private static func srcValue(in tag: String) -> String? {
        guard let match = tag.firstMatch(of: /src\s*=\s*["']([^"']+)["']/.ignoresCase()) else { return nil }
        return String(match.1).replacingOccurrences(of: "&amp;", with: "&")
    }

    // MARK: - RTFD parçaları

    private static func attachment(_ image: WebSafeImage, index: Int) -> NSAttributedString {
        let wrapper = FileWrapper(regularFileWithContents: image.data)
        wrapper.preferredFilename = "gorsel-\(index + 1).\(image.fileExtension)"
        let result = NSMutableAttributedString(attachment: NSTextAttachment(fileWrapper: wrapper))
        result.append(NSAttributedString(string: "\n"))
        return result
    }

    /// HTML parçasından kaba düz metin: blok etiketleri satır sonuna, maddeler "•"ye çevrilir.
    private static func plainText(fromHTML html: String) -> String {
        var text = html
            .replacing(/<style[\s\S]*?<\/style>/.ignoresCase(), with: "")
            .replacing(/<script[\s\S]*?<\/script>/.ignoresCase(), with: "")
            .replacing(/<br\s*\/?>/.ignoresCase(), with: "\n")
            .replacing(/<li\b[^>]*>/.ignoresCase(), with: "• ")
            .replacing(/<\/(p|div|li|h[1-6]|tr|blockquote|pre)>/.ignoresCase(), with: "\n")
            .replacing(/<[^>]+>/, with: "")

        let entities = ["&nbsp;": " ", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&amp;": "&"]
        for (entity, value) in entities {
            text = text.replacingOccurrences(of: entity, with: value)
        }
        return text.replacing(/\n{3,}/, with: "\n\n")
    }
}
