//
//  NotchPointApp.swift
//  NotchPoint
//

import SwiftUI

@main
struct NotchPointApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Dock ikonu olmadığı için uygulamaya erişim (Ayarlar / Çık) menü çubuğundan.
        MenuBarExtra("NotchPoint", systemImage: "rectangle.topthird.inset.filled") {
            MenuBarMenu()
                .localizedRoot()
        }

        Settings {
            SettingsView()
                .localizedRoot()
        }
    }
}

/// Menü çubuğu simgesinin menüsü.
private struct MenuBarMenu: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        // `SettingsLink` zaten açık olan pencereyi öne getirmiyor.
        Button(loc("Ayarlar…")) { openSettings.openInFront() }
        .keyboardShortcut(",")

        #if DEBUG
        Button {
            WarningGallery.show()
        } label: {
            Text(verbatim: "Uyarı vitrini (Debug)")
        }
        #endif

        Divider()

        Button(loc("NotchPoint'dan Çık")) {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
