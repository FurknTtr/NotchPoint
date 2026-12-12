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
    var body: some View {
        SettingsLink {
            Text(loc("Ayarlar…"))
        }
        .keyboardShortcut(",")

        Divider()

        Button(loc("NotchPoint'dan Çık")) {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
