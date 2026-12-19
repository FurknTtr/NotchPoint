//
//  AccessibilityAccess.swift
//  NotchPoint
//

import AppKit
import ApplicationServices

/// macOS Erişilebilirlik izni (yeni macOS'ta adı "Aygıt Denetimi ve Veri Erişimi"). Ajan
/// uygulamalarının penceresine yazmak ve düğmelerine basmak için gerekiyor (AppAX).
@Observable
final class AccessibilityAccess {
    static let shared = AccessibilityAccess()

    private(set) var isTrusted = AXIsProcessTrusted()

    private init() {}

    func refresh() {
        isTrusted = AXIsProcessTrusted()
    }

    /// NotchPoint'i sistem listesine ekletir (sistemin kendi sorusu) ve ilgili ayar sayfasını açar.
    func request() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        isTrusted = AXIsProcessTrustedWithOptions(options)
        guard !isTrusted,
              let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        else { return }
        NSWorkspace.shared.open(url)
    }
}
