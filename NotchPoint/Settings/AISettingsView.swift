//
//  AISettingsView.swift
//  NotchPoint
//

import SwiftUI

/// AI sekmesinin ayarları. Eski CLI sohbeti kaldırıldı; yeni panel geldikçe ayarları buraya eklenecek.
struct AISettingsView: View {
    var body: some View {
        Form {
            PanelSizeSection(tab: .ai)
        }
        .formStyle(.grouped)
    }
}
