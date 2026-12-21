//
//  MusicSettingsView.swift
//  NotchPoint
//

import AuthenticationServices
import SwiftUI

/// Ayarlar › Müzik: Spotify Web API bağlantısı (beğenme, sıradakiler, arama için).
struct MusicSettingsView: View {
    @Bindable private var settings = AppSettings.shared
    private let auth = SpotifyAuth.shared

    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var isConnecting = false
    @State private var errorText: String?

    var body: some View {
        Form {
            Section {
                Toggle(loc("Hareketli görünüm"), isOn: $settings.musicMotion)
                if settings.musicMotion {
                    Picker(loc("Işığın hızı"), selection: $settings.musicMotionSpeed) {
                        ForEach(MusicMotionSpeed.allCases) { speed in
                            Text(speed.title).tag(speed)
                        }
                    }
                }
            } header: {
                Text(loc("Görünüm"))
            } footer: {
                Text(loc("Şarkı çalarken Müzik sekmesinin arkasındaki kapak renginde ışık kayar, sekme çubuğundaki Müzik düğmesinin çevresi kapak renginde titreşir (Müzik seçiliyken beyazla birlikte). Kapalıyken ikisi de sabit durur. Varsayılan olarak macOS'un \"Hareketi azalt\" ayarına uyar. Dinamik: genel hız şarkının temposundan (BPM), şarkı içindeki dalgalanma zamanlı sözlerden gelir; bunun için sözler arka planda yüklenir, şarkının adı ve sanatçısı tempo için Deezer'a sorulur. Tempo bulunamazsa sadece sözlere, söz de yoksa Orta hıza göre akar."))
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(loc("İmleç gelince Müzik'ten aç"), isOn: $settings.musicOpensOnMediaKeys)
            } header: {
                Text(loc("Çentik açma öngörüsü"))
            } footer: {
                Text(loc("Klavyedeki medya tuşlarıyla (F7, F8, F9) şarkıyı değiştirince ya da durdurunca, imleci çentiğe getirince Müzik açılır."))
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent(loc("Durum")) {
                    Text(auth.isConnected ? loc("Bağlı") : loc("Bağlı değil"))
                        .foregroundStyle(auth.isConnected ? .green : .secondary)
                }

                TextField("Client ID", text: $settings.spotifyClientID, prompt: Text(loc("developer.spotify.com'daki Client ID")))
                    .disabled(auth.isConnected)

                HStack {
                    if auth.isConnected {
                        Button(loc("Bağlantıyı kes"), role: .destructive, action: auth.disconnect)
                    } else {
                        Button(loc("Spotify'a bağlan"), action: connect)
                            .disabled(settings.spotifyClientID.isEmpty || isConnecting)
                    }
                    if isConnecting {
                        ProgressView().controlSize(.small)
                    }
                }

                if let errorText {
                    Text(errorText)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Spotify")
            } footer: {
                Text(loc("Beğenme, sıradakiler ve arama için gerekir. Çalma, karıştırma ve albümü çalma bağlantısız da çalışır."))
                    .foregroundStyle(.secondary)
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Self.markdown(loc("1. Spotify'ın geliştirici sayfasını aç, **Create app** de:")))
                    copyRow(SpotifyAuth.dashboardAddress)
                    Text(loc("2. Redirect URI olarak birebir şunu ekle:"))
                    copyRow(SpotifyAuth.redirectURI)
                    Text(Self.markdown(loc("3. \"Which API/SDKs are you planning to use?\" › **Web API** işaretle, kaydet.")))
                    Text(Self.markdown(loc("4. Uygulamanın **Settings** sayfasındaki Client ID'yi yukarı yapıştır, **Spotify'a bağlan**.")))
                }
                .font(.callout)
            } header: {
                HStack {
                    Text(loc("Bir kerelik kurulum"))
                    Spacer()
                    Label(loc("Spotify Premium gerekli"), systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.yellow)
                }
            }
        }
        .formStyle(.grouped)
    }

    /// Tek tıkla kopyalanan satır (adres, Redirect URI).
    private func copyRow(_ text: String) -> some View {
        HStack {
            Text(text)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
            Button(loc("Kopyala")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                ClipboardMonitor.shared.noteOwnCopy()
            }
            .controlSize(.small)
        }
    }

    /// **kalın** işaretli metin. `LocalizedStringKey` kullanılmaz: zaten çevrilmiş metni sistemin diline göre bir
    /// kez daha çeviriyordu (Türkçe arayüzde 3. ve 4. adım İngilizce çıkıyordu).
    private static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text)) ?? AttributedString(text)
    }

    private func connect() {
        errorText = nil
        isConnecting = true
        Task {
            defer { isConnecting = false }
            do {
                let request = try auth.makeAuthorizationRequest()
                let callbackURL = try await webAuthenticationSession.authenticate(
                    using: request.url,
                    callbackURLScheme: SpotifyAuth.callbackScheme
                )
                try await auth.completeAuthorization(callbackURL: callbackURL, verifier: request.verifier)
                // Çalan şarkının beğenilme durumu hemen görünsün.
                SpotifyFeatures.shared.trackDidChange(uri: NowPlaying.shared.trackID)
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                // Kullanıcı tarayıcıyı kapattı; hata gösterilmez.
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}
