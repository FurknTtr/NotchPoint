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
            SettingsLink {
                Text("Ayarlar…")
            }
            .keyboardShortcut(",")

            Divider()

            Button("NotchPoint'dan Çık") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }

        Settings {
            SettingsView()
        }
    }
}
