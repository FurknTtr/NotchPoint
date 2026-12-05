//
//  NotchKeyboard.swift
//  NotchPoint
//

import Foundation

/// Panelde klavyeyle gezinme: iki kat.
/// - **Sekme çubuğu** (`isTabBarFocused`): ← → sekme değiştirir, ↓ / ⏎ sekmenin içine iner, Esc kapatır.
/// - **Sekmenin içi**: oklar sekmenin kendi öğelerinde gezer; en üstte ↑ (veya Esc) çubuğa çıkar.
/// Tuşlar sadece panel klavyeyi almışken çalışır (kısayolla açılınca veya panele tıklanınca).
@Observable
final class NotchKeyboard {
    static let shared = NotchKeyboard()

    /// Seçili sekmenin etrafında odak çerçevesi; oklar sekmeler arasında gezer.
    private(set) var isTabBarFocused = false

    /// Sekmenin içine inilince artar; sekmeler buna bakıp kendi odağını alır (ör. Dosyalar ilk öğeyi seçer).
    private(set) var contentFocusRequest = 0

    private init() {}

    func focusTabBar() {
        isTabBarFocused = true
    }

    /// Sekmenin içine in (↓ / ⏎).
    func focusContent() {
        isTabBarFocused = false
        contentFocusRequest += 1
    }

    /// Panel kapanınca veya fareyle kullanılınca.
    func reset() {
        isTabBarFocused = false
    }
}
