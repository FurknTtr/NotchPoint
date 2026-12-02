//
//  SettingsView.swift
//  NotchPoint
//

import SwiftUI

/// Ayarlar penceresi: çentikteki her sekme için ayrı bir sekme.
struct SettingsView: View {
    var body: some View {
        TabView {
            Tab(NotchTab.files.title, systemImage: NotchTab.files.symbol) {
                FilesSettingsView()
            }

            Tab(NotchTab.clipboard.title, systemImage: NotchTab.clipboard.symbol) {
                ClipboardSettingsView()
            }

            Tab(NotchTab.ai.title, systemImage: NotchTab.ai.symbol) {
                AISettingsView()
            }

            Tab(NotchTab.music.title, systemImage: NotchTab.music.symbol) {
                UpcomingSettingsPane(tab: .music, upcoming: [
                    "Spotify / Apple Music tercihi",
                ])
            }
        }
        .frame(width: 640, height: 440)
    }
}

/// Henüz uygulanmamış sekmelerin ayar sayfası: gelecek ayarları listeler.
private struct UpcomingSettingsPane: View {
    let tab: NotchTab
    let upcoming: [String]

    var body: some View {
        Form {
            // Müzik paneli sabit boyutlu; diğer sekmelerde seçilebilir.
            if tab != .music {
                PanelSizeSection(tab: tab)
            }

            Section {
                ForEach(upcoming, id: \.self) { item in
                    Label(item, systemImage: "circle.dashed")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("\(tab.title) ayarları sonraki aşamada gelecek")
            }
        }
        .formStyle(.grouped)
    }
}

/// Sekmenin çentik panelindeki boyutu: Orta / Büyük.
struct PanelSizeSection: View {
    let tab: NotchTab
    private let settings = AppSettings.shared

    var body: some View {
        Section {
            Picker("Panel boyutu", selection: Binding(
                get: { settings.panelSize(for: tab) },
                set: { settings.setPanelSize($0, for: tab) }
            )) {
                ForEach(PanelSize.allCases) { size in
                    Text(size.title).tag(size)
                }
            }
            .pickerStyle(.segmented)
        } footer: {
            Text("\(tab.title) sekmesi açıkken çentik bu boyutta açılır.")
                .foregroundStyle(.secondary)
        }
    }
}
