//
//  AskAIMenu.swift
//  NotchPoint
//

import SwiftUI

/// Sağ tık menülerindeki "AI'a sor" öğeleri (Dosyalar, desk, Pano).
/// Üstteki öğe en son kullanılan sağlayıcıya gider; alt menüden istenen seçilir.
/// Tıklanınca panel AI sekmesine geçer, yeni sohbet açılır ve içerik soru kutusuna hazırlanır.
struct AskAIMenu: View {
    /// Soru kutusuna yazılacak metin (ör. Pano'daki bir metin).
    var text: String?
    /// Soruya eklenecek dosyalar.
    var files: [URL] = []

    var body: some View {
        let current = AIChat.shared.provider

        Divider()

        Button(loc("\(current.titleDative) sor")) {
            ask(provider: current)
        }

        Menu(loc("AI'a sor")) {
            ForEach(AIProvider.allCases) { provider in
                Button(provider.title) { ask(provider: provider) }
                    .disabled(provider.executable == nil)
            }
        }
    }

    private func ask(provider: AIProvider) {
        Self.ask(text: text, files: files, provider: provider)
    }

    /// Menü dışından da kullanılır (Pano kartındaki AI baloncuğu): AI sekmesine geçer, içeriği
    /// soru kutusuna hazırlar; soruyu kullanıcı yazar.
    static func ask(text: String? = nil, files: [URL] = [], provider: AIProvider = AIChat.shared.provider) {
        AIChat.shared.prepareQuestion(text: text, files: files, provider: provider)
        NotchCommands.showTab(.ai)
    }
}
