//
//  AgentGlowColor.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Çentik ışığının ajan başına rengi: varsayılan marka rengi, Ayarlar › AI'dan değiştirilebilir.
extension CodingAgent {
    var defaultGlowColor: Color {
        switch self {
        case .claudeCode: Color(red: 0.85, green: 0.47, blue: 0.34)
        case .antigravity: Color(red: 0.26, green: 0.52, blue: 0.96)
        case .codex: .white
        }
    }

    var glowColor: Color {
        AppSettings.shared.agentGlowColors[rawValue].flatMap { Color(hex: $0) } ?? defaultGlowColor
    }

    var hasCustomGlowColor: Bool {
        AppSettings.shared.agentGlowColors[rawValue] != nil
    }

    /// `nil`: varsayılana dön.
    func setGlowColor(_ color: Color?) {
        AppSettings.shared.agentGlowColors[rawValue] = color.flatMap(\.hexString)
    }
}

extension Color {
    /// "#RRGGBB" → renk.
    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }

    /// Bu rengin üstünde okunan yazı/simge rengi: açık renkte (Codex'in beyazı gibi) siyah, değilse beyaz.
    var readableForeground: Color {
        guard let rgb = NSColor(self).usingColorSpace(.sRGB) else { return .white }
        let brightness = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent
        return brightness > 0.7 ? .black : .white
    }

    /// sRGB "#RRGGBB" (saydamlık atılır).
    var hexString: String? {
        guard let rgb = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        let channels = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
            .map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", channels[0], channels[1], channels[2])
    }
}
