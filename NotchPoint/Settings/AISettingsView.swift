//
//  AISettingsView.swift
//  NotchPoint
//

import SwiftUI

/// AI sekmesinin ayarları: kurulu kodlama ajanları ve bağlantıları, panel boyutu.
struct AISettingsView: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Form {
            AgentSettingsSection()
            PanelSizeSection(tab: .ai)

            Section {
                Toggle(loc("İmleç gelince AI'dan aç"), isOn: $settings.aiOpensOnNotice)
            } header: {
                Text(loc("Çentik açma öngörüsü"))
            } footer: {
                Text(loc("Bir ajan izin istediğinde, soru sorduğunda ya da işini bitirdiğinde, imleci çentiğe getirince AI açılır. Çentiğin ajanın renginde yanıp sönmesi bu ayardan bağımsız."))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
