//
//  AISettingsView.swift
//  NotchPoint
//

import SwiftUI

/// AI sekmesinin ayarları: kurulu kodlama ajanları ve bağlantıları, panel boyutu.
struct AISettingsView: View {
    var body: some View {
        Form {
            AgentSettingsSection()
            PanelSizeSection(tab: .ai)
        }
        .formStyle(.grouped)
    }
}
