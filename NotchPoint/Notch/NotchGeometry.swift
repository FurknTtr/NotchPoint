//
//  NotchGeometry.swift
//  NotchPoint
//

import AppKit

/// Ekrandaki çentiğin (veya çentiksiz ekranlarda hap şeklinin) ölçüleri ve konumu.
/// Tüm dikdörtgenler AppKit ekran koordinatlarındadır (sol-alt köşe orijin).
struct NotchGeometry {
    let screen: NSScreen
    let hasNotch: Bool
    /// Kapalı durumdaki gövde boyutu (çentiğin kendisi ya da hap).
    let closedSize: CGSize

    static let pillSize = CGSize(width: 180, height: 24)

    init(screen: NSScreen) {
        self.screen = screen

        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            hasNotch = true
            let width = screen.frame.width - left.width - right.width
            closedSize = CGSize(width: width, height: screen.safeAreaInsets.top)
        } else {
            hasNotch = false
            closedSize = Self.pillSize
        }
    }

    /// Çentikli ekranı tercih eder; yoksa ana ekranı kullanır.
    static func preferredScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// Ekranın üst ortasına yaslanmış, verilen boyutta dikdörtgen.
    func topCenteredRect(size: CGSize) -> NSRect {
        NSRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }
}
