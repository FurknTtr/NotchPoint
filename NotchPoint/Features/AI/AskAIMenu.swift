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

        Button("\(current.titleDative) sor") {
            ask(provider: current)
        }

        Menu("AI'a sor") {
            ForEach(AIProvider.allCases) { provider in
                Button(provider.title) { ask(provider: provider) }
                    .disabled(provider.executable == nil)
            }
        }
    }

    private func ask(provider: AIProvider) {
        AIChat.shared.prepareQuestion(text: text, files: files, provider: provider)
        NotchCommands.showTab(.ai)
    }
}
