//
//  HTMLSanitizer.swift
//  NotchPoint
//

import Foundation

/// macOS'un HTML → RTF çevirisi ana iş parçacığında çalışır ve HTML'deki görselleri,
/// stilleri internetten indirmeye çalışabilir; büyük bir sayfada arayüz saniyelerce donabilir.
/// Çeviriden önce dış kaynaklar çıkarılır; görsellerin yerine "[🖼 Görsel]" işareti konur.
/// Metne, noktalamaya ve satır yapısına dokunulmaz (sadece etiketler değişir).
nonisolated enum HTMLSanitizer {
    static var imagePlaceholder: String { loc("[🖼 Görsel]") }
    static var failedImagePlaceholder: String { loc("[🖼 Görsel alınamadı]") }

    static func removingExternalResources(from html: Data) -> Data {
        guard var source = String(data: html, encoding: .utf8) else { return html }

        // Görseller → yer tutucu (alt metni varsa onunla).
        source = source.replacing(/<img\b[^>]*>/.ignoresCase()) { match in
            let tag = String(match.output)
            if let alt = tag.firstMatch(of: /alt\s*=\s*["']([^"']*)["']/.ignoresCase()),
               !alt.1.trimmingCharacters(in: .whitespaces).isEmpty {
                return loc("[🖼 Görsel: \(alt.1)]")
            }
            return imagePlaceholder
        }

        // İçeriğiyle birlikte atılan dış kaynaklar.
        source = source
            .replacing(/<(script|style|iframe|video|audio|object|picture|svg)\b[\s\S]*?<\/\1>/.ignoresCase(), with: "")
            // Tek etiketli dış kaynaklar.
            .replacing(/<(link|source|embed|track|iframe|video|audio)\b[^>]*>/.ignoresCase(), with: "")
            // Satır içi stillerdeki arka plan görselleri.
            .replacing(/url\([^)]*\)/.ignoresCase(), with: "none")

        return Data(source.utf8)
    }
}
