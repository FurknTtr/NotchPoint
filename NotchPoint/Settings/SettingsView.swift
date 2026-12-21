//
//  SettingsView.swift
//  NotchPoint
//

import SwiftUI

/// Ayarlar penceresinde açık olan sekme; çentikteki yönlendirmeler (ör. "Ajanları bağla") doğrudan ilgili sekmeyi açar.
@Observable
final class SettingsRouter {
    static let shared = SettingsRouter()

    enum Page: Hashable { case general, files, clipboard, ai, music }

    var page: Page = .general

    private init() {}
}

/// Ayarlar penceresi: çentikteki her sekme için ayrı bir sekme.
struct SettingsView: View {
    @Bindable private var router = SettingsRouter.shared

    var body: some View {
        TabView(selection: $router.page) {
            Tab(loc("Genel"), systemImage: "gearshape", value: SettingsRouter.Page.general) {
                GeneralSettingsView()
            }

            Tab(NotchTab.files.title, systemImage: NotchTab.files.symbol, value: SettingsRouter.Page.files) {
                FilesSettingsView()
            }

            Tab(NotchTab.clipboard.title, systemImage: NotchTab.clipboard.symbol, value: SettingsRouter.Page.clipboard) {
                ClipboardSettingsView()
            }

            Tab(NotchTab.ai.title, systemImage: NotchTab.ai.symbol, value: SettingsRouter.Page.ai) {
                AISettingsView()
            }

            Tab(NotchTab.music.title, systemImage: NotchTab.music.symbol, value: SettingsRouter.Page.music) {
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
    /// `page` verilirse Ayarlar o sekmede açılır.
    func openInFront(_ page: SettingsRouter.Page? = nil) {
        if let page { SettingsRouter.shared.page = page }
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
            // Açılınca klavye odağı ilk sekmeye (Genel'in dişlisi) düşüp mavi vurgu bırakıyordu; odak kimsede kalmasın.
            window.makeFirstResponder(nil)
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
