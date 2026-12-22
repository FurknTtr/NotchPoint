//
//  AISettingsView.swift
//  NotchPoint
//

import SwiftUI

/// AI sekmesinin ayarları: panel boyutu, kurulu kodlama ajanları ve bağlantıları.
struct AISettingsView: View {
    var body: some View {
        Form {
            Section(loc("Görünüm")) {
                PanelSizePicker(tab: .ai)
            }

            AgentSettingsSection()
        }
        .formStyle(.grouped)
    }
}
