//
//  MusicSettingsView.swift
//  NotchPoint
//

import AuthenticationServices
import SwiftUI

/// Ayarlar › Müzik: hareketli görünüm ve Spotify Web API bağlantısı (beğenme, sıradakiler, arama için).
struct MusicSettingsView: View {
    @Bindable private var settings = AppSettings.shared
    private let auth = SpotifyAuth.shared

    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var isConnecting = false
    @State private var errorText: String?
    @State private var showsSetupGuide = false

    var body: some View {
        Form {
            Section {
                Toggle(loc("Hareketli görünüm"), isOn: $settings.musicMotion)
                if settings.musicMotion {
                    Picker(selection: $settings.musicMotionSpeed) {
                        ForEach(MusicMotionSpeed.allCases) { speed in
                            Text(speed.title).tag(speed)
                        }
                    } label: {
                        HelpLabel(
                            title: loc("Işığın hızı"),
                            help: loc("Dinamik: genel hız şarkının temposundan (BPM), şarkı içindeki dalgalanma zamanlı sözlerden gelir. Bunun için sözler arka planda yüklenir, şarkının adı ve sanatçısı tempo için Deezer'a sorulur. Tempo bulunamazsa sadece sözlere, söz de yoksa Orta hıza göre akar.")
                        )
                    }
                }
            } header: {
                Text(loc("Görünüm"))
            } footer: {
                Text(loc("Şarkı çalarken arkadaki ışık ve Müzik düğmesinin çevresi hareket eder. Varsayılan olarak macOS'un \"Hareketi azalt\" ayarına uyar."))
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
                    if !auth.isConnected {
                        Spacer()
                        // Baloncukta değil, aynı sayfada: kullanıcı tarayıcıya gidip gelirken açık kalmalı.
                        DisclosureLink(title: loc("Client ID'yi nasıl alırım?"), isExpanded: $showsSetupGuide)
                    }
                }

                if let errorText {
                    Text(errorText)
                        .font(.callout)
                        .foregroundStyle(.red)
                }

                if showsSetupGuide, !auth.isConnected {
                    SpotifySetupGuide()
                }
            } header: {
                HStack {
                    Text("Spotify")
                    if !auth.isConnected {
                        Spacer()
                        Label(loc("Spotify Premium gerekli"), systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.yellow)
                    }
                }
            } footer: {
                Text(loc("Beğenme, sıradakiler ve arama için gerekir. Çalma, karıştırma ve albümü çalma bağlantısız da çalışır."))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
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
