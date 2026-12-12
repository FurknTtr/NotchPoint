//
//  GeneralSettingsView.swift
//  NotchPoint
//

import SwiftUI

/// Sekmelere bağlı olmayan ayarlar.
struct GeneralSettingsView: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Form {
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
                Toggle(loc("Panelde Caffeinate düğmesini göster"), isOn: $settings.showsCaffeinateToggle)
            } header: {
                Text("Caffeinate")
            } footer: {
                Text(loc("Açıkken Mac ve ekran boşta kalınca uyumaz (Terminal'deki caffeinate -d gibi). Kapağı kapatınca uyku yine olur. NotchPoint her açıldığında kapalı başlar. Düğme gizlenirse Caffeinate de kapanır."))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
