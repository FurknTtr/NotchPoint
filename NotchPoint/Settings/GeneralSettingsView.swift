//
//  GeneralSettingsView.swift
//  NotchPoint
//

import SwiftUI

/// Sekmelere bağlı olmayan ayarlar.
struct GeneralSettingsView: View {
    @Bindable private var settings = AppSettings.shared
    private let launchAtLogin = LaunchAtLogin.shared

    var body: some View {
        Form {
            Section {
                Picker(selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title).tag(language)
                    }
                } label: {
                    HelpLabel(
                        title: loc("Dil"),
                        help: loc("Seçmezsen sistemin dili kullanılır. Dosya seçme penceresi gibi macOS'a ait yerler NotchPoint yeniden açılınca değişir.")
                    )
                }
                Toggle(loc("Şarkı çalarken kapak rengini bütün sekmelerde göster"), isOn: $settings.musicBackdropEverywhere)
                Toggle(isOn: $settings.showsCaffeinateToggle) {
                    HelpLabel(
                        title: loc("Panelde Caffeinate düğmesini göster"),
                        help: loc("Açıkken Mac ve ekran boşta kalınca uyumaz (Terminal'deki caffeinate -d gibi). Kapağı kapatınca uyku yine olur. NotchPoint her açıldığında kapalı başlar. Düğme gizlenirse Caffeinate de kapanır.")
                    )
                }
            } header: {
                Text(loc("Görünüm"))
            }

            PredictionSection()

            Section {
                Toggle(loc("Mac açılınca NotchPoint'i başlat"), isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.setEnabled($0) }
                ))
                if launchAtLogin.needsApproval {
                    HStack {
                        Text(loc("Sistem Ayarları'nda kapatılmış; oradan açılabilir."))
                            .foregroundStyle(.orange)
                        Spacer()
                        Button(loc("Giriş Öğeleri'ni aç")) { launchAtLogin.openLoginItems() }
                    }
                }
                if let problem = launchAtLogin.problem {
                    Text(problem)
                        .foregroundStyle(.orange)
                }
            } header: {
                Text(loc("Başlangıç"))
            } footer: {
                Text(loc("NotchPoint arka planda açılır, sadece çentikte görünür."))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        // Sistem Ayarları'nda değiştirilmiş olabilir.
        .onAppear { launchAtLogin.refresh() }
    }
}
