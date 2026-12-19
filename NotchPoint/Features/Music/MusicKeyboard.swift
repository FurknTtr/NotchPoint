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
    case lyrics, search
}

/// Ok tuşlarının hangi öğeye götüreceği. Ekrandaki yerleşimi izler: solda kontroller (üstlerinde beğeni), ortada
/// açıksa arama alanı, sağda baloncuklar (Sözler, altında büyüteç).
/// - Kontrollerde ← → yan yana, sondaki → sağdaki bloğa; ↑ beğeniye, beğeni yoksa sekme çubuğuna.
/// - Beğenide ↓ gelinen kontrole, → sağdaki bloğa, ↑ sekme çubuğuna.
/// - Baloncuklarda ↑ ↓ alt alta, en üstte ↑ sekme çubuğuna; ← soldaki bloğa.
/// Bloklar arası geçiş hep son kontrol (tekrarla, yoksa ileri) ile Sözler arasında; arama açıksa önce ona uğrar.
struct MusicKeyNavigator {
    /// Alt sıra, soldan sağa (beğeni hariç).
    let controls: [MusicKey]
    let hasLike: Bool
    let bubbles: [MusicKey]
    /// Sağ alanda klavyeyle girilebilen bir alan var mı (bağlı Spotify'da arama).
    let hasPane: Bool
    /// Beğeniye çıkılan kontrol; ↓ ile oraya dönülür.
    var lastControl = MusicKey.playPause

    enum Target: Equatable {
        case key(MusicKey)
        case tabBar
        case pane
        case none
    }

    /// Soldaki bloktan sağa ve sağdakinden sola geçiş.
    private var rightOfControls: Target { hasPane ? .pane : rightOfPane }
    private var leftOfBubbles: Target { hasPane ? .pane : leftOfPane }
    /// Arama alanından çıkış.
    var rightOfPane: Target { bubbles.first.map(Target.key) ?? .none }
    var leftOfPane: Target { controls.last.map(Target.key) ?? .none }

    func target(from current: MusicKey, _ direction: MoveDirection) -> Target {
        if current == .like {
            switch direction {
            case .left: return .none
            case .right: return rightOfControls
            case .up: return .tabBar
            case .down: return .key(controls.contains(lastControl) ? lastControl : .playPause)
            }
        }
        if let index = controls.firstIndex(of: current) {
            switch direction {
            case .left: return index > 0 ? .key(controls[index - 1]) : .none
            case .right: return index + 1 < controls.count ? .key(controls[index + 1]) : rightOfControls
            case .up: return hasLike ? .key(.like) : .tabBar
            case .down: return .none
            }
        }
        if let index = bubbles.firstIndex(of: current) {
            switch direction {
            case .up: return index > 0 ? .key(bubbles[index - 1]) : .tabBar
            case .down: return index + 1 < bubbles.count ? .key(bubbles[index + 1]) : .none
            case .left: return leftOfBubbles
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
