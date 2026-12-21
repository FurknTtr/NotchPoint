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
                Text(loc("NotchPoint arka planda açılır, sadece çentikte görünür. macOS bunu Sistem Ayarları › Genel › Giriş Öğeleri'nde gösterir; oradan da kapatılabilir."))
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker(loc("Dil"), selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title).tag(language)
                    }
                }
            } footer: {
                Text(loc("Seçmezsen sistemin dili kullanılır. Dosya seçme penceresi gibi macOS'a ait yerler NotchPoint yeniden açılınca değişir."))
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(loc("Kapak rengini bütün sekmelerde göster"), isOn: $settings.musicBackdropEverywhere)
            } header: {
                Text(loc("Müzik"))
            } footer: {
                Text(loc("Şarkı çalarken Müzik sekmesinin arkasındaki kapak renginde ışık diğer sekmelerde de görünür. Işığın hareketi Ayarlar › Müzik'ten açılıp kapanır."))
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(loc("Panelde Caffeinate düğmesini göster"), isOn: $settings.showsCaffeinateToggle)
            } header: {
                Text("Caffeinate")
            } footer: {
                Text(loc("Açıkken Mac ve ekran boşta kalınca uyumaz (Terminal'deki caffeinate -d gibi). Kapağı kapatınca uyku yine olur. NotchPoint her açıldığında kapalı başlar. Düğme gizlenirse Caffeinate de kapanır."))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        // Sistem Ayarları'nda değiştirilmiş olabilir.
        .onAppear { launchAtLogin.refresh() }
    }
}
