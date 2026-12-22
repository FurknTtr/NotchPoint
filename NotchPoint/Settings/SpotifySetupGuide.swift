//
//  SpotifySetupGuide.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Ayarlar › Müzik'te "Client ID'yi nasıl alırım?" ile açılan satırlar: kullanıcının kendi Spotify uygulamasını
/// açıp Client ID'yi alması. Form'un içindeki bölüme satır olarak eklenir.
/// Ortadaki satır Spotify'ın "Create app" formunun karşılığı; alan adları orada yazdığı gibi, çevrilmez.
struct SpotifySetupGuide: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                instruction(loc("1. Spotify'ın geliştirici sayfasını aç, **Create app**'e bas."))
                Text(verbatim: SpotifyAuth.dashboardAddress)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer()
            CopyButton(text: SpotifyAuth.dashboardAddress)
            if let url = URL(string: "https://" + SpotifyAuth.dashboardAddress) {
                Button(loc("Aç")) { NSWorkspace.shared.open(url) }
                    .controlSize(.small)
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            instruction(loc("2. Açılan formu bunlarla doldur."))
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 8) {
                field("App name", "NotchPoint")
                field("App description", loc("NotchPoint için kişisel Spotify bağlantısı"))
                field("Redirect URIs", SpotifyAuth.redirectURI)
            }
            .padding(.leading, 16)
            instruction(loc("Redirect URI'yi yapıştırınca **Add**'e bas. \"Which API/SDKs are you planning to use?\" sorusunda **Web API**'yi işaretle, şartları onaylayıp **Save** de."))
                .padding(.leading, 16)
        }

        instruction(loc("3. Uygulamanın **Settings** sayfasındaki **Client ID**'yi kopyala, yukarıdaki alana yapıştır ve **Spotify'a bağlan** de."))
    }

    private func field(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(verbatim: name)
                .foregroundStyle(.secondary)
                .fixedSize()
            Text(verbatim: value)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            CopyButton(text: value)
        }
    }

    /// **kalın** işaretli metin. `LocalizedStringKey` kullanılmaz: zaten çevrilmiş metni sistemin diline göre bir
    /// kez daha çeviriyordu. Sadece satır içi işaretler okunur; yoksa baştaki "1." liste sayılıp siliniyor.
    private func instruction(_ text: String) -> some View {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return Text((try? AttributedString(markdown: text, options: options)) ?? AttributedString(text))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Metni panoya koyar, kısa süre yeşil "Kopyalandı" yazar. Genişliği iki yazının uzununa göre sabit, satır oynamaz.
private struct CopyButton: View {
    let text: String

    @State private var isCopied = false
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        Button(action: copy) {
            ZStack {
                Text(loc("Kopyala")).opacity(isCopied ? 0 : 1)
                Text(loc("Kopyalandı"))
                    .foregroundStyle(.green)
                    .opacity(isCopied ? 1 : 0)
            }
        }
        .controlSize(.small)
        .accessibilityLabel(isCopied ? loc("Kopyalandı") : loc("Kopyala"))
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ClipboardMonitor.shared.noteOwnCopy()
        isCopied = true
        resetTask?.cancel()
        resetTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { isCopied = false }
        }
    }
}
