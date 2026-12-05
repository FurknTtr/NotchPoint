//
//  MusicKeyboard.swift
//  NotchPoint
//

import SwiftUI

/// Müzik sekmesinde klavyeyle odaklanılabilen öğeler. Yerleşim ekrandaki gibi:
/// kontroller yatay sıra (altta solda), baloncuklar dikey sütun (sağda).
enum MusicKey: Hashable {
    // Kontroller
    case shuffle, previous, playPause, next, repeatMode, like
    // Baloncuklar
    case askAbout, askWithLyrics, lyrics, search
}

/// Ok tuşlarının hangi öğeye götüreceği. Ekrandaki yerleşimi izler:
/// - Kontrollerde ← → yan yana; sondaki → baloncuklara (en alttakine) geçer; ↑ sekme çubuğuna.
/// - Baloncuklarda ↑ ↓ alt alta; en üstte ↑ sekme çubuğuna; ← sağ alan açıksa (arama) oraya,
///   değilse kontrollere geçer.
struct MusicKeyNavigator {
    let controls: [MusicKey]
    let bubbles: [MusicKey]
    /// Sağ alanda klavyeyle girilebilen bir alan var mı (Spotify araması).
    let hasPane: Bool

    enum Target: Equatable {
        case key(MusicKey)
        case tabBar
        case pane
        case none
    }

    func target(from current: MusicKey, _ direction: MoveDirection) -> Target {
        if let index = controls.firstIndex(of: current) {
            switch direction {
            case .left: return index > 0 ? .key(controls[index - 1]) : .none
            case .right:
                if index + 1 < controls.count { return .key(controls[index + 1]) }
                return bubbles.last.map(Target.key) ?? .none
            case .up: return .tabBar
            case .down: return .none
            }
        }
        if let index = bubbles.firstIndex(of: current) {
            switch direction {
            case .up: return index > 0 ? .key(bubbles[index - 1]) : .tabBar
            case .down: return index + 1 < bubbles.count ? .key(bubbles[index + 1]) : .none
            case .left:
                if hasPane { return .pane }
                return controls.last.map(Target.key) ?? .none
            case .right: return .none
            }
        }
        return .none
    }

    enum MoveDirection { case left, right, up, down }
}

extension View {
    /// Klavyeyle odaklanılan öğenin çerçevesi (sekme çubuğundakiyle aynı görünüm).
    func keyFocusRing(_ isFocused: Bool) -> some View {
        overlay {
            if isFocused {
                Capsule().strokeBorder(.white.opacity(0.7), lineWidth: 1.5)
            }
        }
    }
}
