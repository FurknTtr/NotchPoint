//
//  SettingsView.swift
//  NotchPoint
//

import SwiftUI

/// Ayarlar penceresi: çentikteki her sekme için ayrı bir sekme.
struct SettingsView: View {
    var body: some View {
        TabView {
            Tab(loc("Genel"), systemImage: "gearshape") {
                GeneralSettingsView()
            }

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
                MusicSettingsView()
            }
        }
        .frame(width: 640, height: 440)
    }
}

extension OpenSettingsAction {
    /// Ayarlar'ı açar ve her durumda öne getirir.
    /// Ajan uygulama olduğumuz ve tıklama etkin olmayan panelden geldiği için pencere zaten
    /// açıksa `openSettings()` onu öne getirmiyordu; arkada kalıyor, açılmamış gibi görünüyordu.
    func openInFront() {
        NSApp.activate()
        self()
        // Yeni açılan pencere bir sonraki turda oluşur; ondan sonra öne alınır.
        Task { @MainActor in
            // SwiftUI'nin Ayarlar penceresi kimliği: "com_apple_SwiftUI_Settings_window".
            guard let window = NSApp.windows.first(where: {
                $0.identifier?.rawValue.contains("Settings_window") == true
            }) else { return }
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
    }
}

/// Sekmenin çentik panelindeki boyutu: Orta / Büyük.
struct PanelSizeSection: View {
    let tab: NotchTab
    private let settings = AppSettings.shared

    var body: some View {
        Section {
            Picker(loc("Panel boyutu"), selection: Binding(
                get: { settings.panelSize(for: tab) },
                set: { settings.setPanelSize($0, for: tab) }
            )) {
                ForEach(PanelSize.allCases) { size in
                    Text(size.title).tag(size)
                }
            }
            .pickerStyle(.segmented)
        } footer: {
            Text(loc("\(tab.title) sekmesi açıkken çentik bu boyutta açılır."))
                .foregroundStyle(.secondary)
        }
    }
}
