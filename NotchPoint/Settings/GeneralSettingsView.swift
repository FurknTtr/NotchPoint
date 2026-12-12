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
                Toggle("Panelde Caffeinate düğmesini göster", isOn: $settings.showsCaffeinateToggle)
            } header: {
                Text("Caffeinate")
            } footer: {
                Text("Açıkken Mac ve ekran boşta kalınca uyumaz (Terminal'deki caffeinate -d gibi). Kapağı kapatınca uyku yine olur. NotchPoint her açıldığında kapalı başlar. Düğme gizlenirse Caffeinate de kapanır.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
