//
//  ArtworkColor.swift
//  NotchPoint
//

import CoreGraphics
import SwiftUI

/// Kapaktan Müzik görünümüne verilecek renkler: kapak 12×12'ye küçültülür; ana renk canlı (doygun ve parlak)
/// noktaların ağırlıklı ortalaması (gri kapakta gri kalır), ikinci renk tonu belirgin farklı başka bir renk.
nonisolated enum ArtworkColor {
    struct RGB: Sendable, Equatable {
        let red, green, blue: Double
        var color: Color { Color(red: red, green: green, blue: blue) }
    }

    /// Kapağın iki rengi: `main` en baskın renk dilimi (ışığın güçlüsü, Müzik düğmesi, çember); `second` tonu ondan
    /// belirgin farklı ve kapakta yeterince yer kaplayan ikinci renk (soluk ışık), tek renkli kapakta `nil`.
    /// Bütün canlı noktaların ortalaması denendi: farklı renkler karışınca griye kayıyordu (Nevermind'in mavisi bile
    /// "renksiz" çıktı); ortalama sadece kapakta hiç renkli nokta yoksa kullanılır.
    struct Palette: Sendable, Equatable {
        let main: RGB
        let second: RGB?
    }

    /// Ton çemberi 12 dilime bölünür; ikinci renk ana rengin diliminden en az 2 dilim (~60°) uzakta olmalı ve
    /// renkli noktaların en az %15'ini oluşturmalı.
    private static let hueSlices = 12
    private static let minimumSliceDistance = 2
    private static let minimumShare = 0.15

    @concurrent
    static func palette(from image: CGImage) async -> Palette? {
        guard let pixels = pixels(of: image) else { return nil }

        var sum = (red: 0.0, green: 0.0, blue: 0.0, weight: 0.0)
        var slices = [(red: Double, green: Double, blue: Double, weight: Double)](repeating: (0, 0, 0, 0), count: hueSlices)
        var colorfulWeight = 0.0
        for pixel in pixels {
            let (_, saturation, brightness) = pixel.hsb
            // Canlı noktalar ağır basar; hepsi sönükse yine de küçük bir ağırlıkla sayılır.
            let weight = saturation * saturation * brightness + 0.02
            sum.red += pixel.red * weight
            sum.green += pixel.green * weight
            sum.blue += pixel.blue * weight
            sum.weight += weight

            guard pixel.isColorful else { continue }
            let slice = Int(pixel.hsb.hue * Double(hueSlices)) % hueSlices
            let vivid = saturation * saturation * brightness
            slices[slice].red += pixel.red * vivid
            slices[slice].green += pixel.green * vivid
            slices[slice].blue += pixel.blue * vivid
            slices[slice].weight += vivid
            colorfulWeight += vivid
        }
        guard sum.weight > 0 else { return nil }
        guard colorfulWeight > 0, let mainSlice = slices.indices.max(by: { slices[$0].weight < slices[$1].weight }) else {
            return Palette(main: RGB(red: sum.red / sum.weight, green: sum.green / sum.weight, blue: sum.blue / sum.weight),
                           second: nil)
        }
        let top = slices[mainSlice]
        let main = RGB(red: top.red / top.weight, green: top.green / top.weight, blue: top.blue / top.weight)

        let candidates = slices.indices.filter { index in
            let distance = abs(index - mainSlice)
            return min(distance, hueSlices - distance) >= minimumSliceDistance
                && slices[index].weight >= colorfulWeight * minimumShare
        }
        let second = candidates.max { slices[$0].weight < slices[$1].weight }.map { index in
            let slice = slices[index]
            return RGB(red: slice.red / slice.weight, green: slice.green / slice.weight, blue: slice.blue / slice.weight)
        }
        return Palette(main: main, second: second)
    }

    /// Kapak 12×12'ye küçültülüp noktaları okunur.
    private static func pixels(of image: CGImage) -> [RGB]? {
        let side = 12
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        return stride(from: 0, to: bytes.count, by: 4).map { index in
            RGB(red: Double(bytes[index]) / 255, green: Double(bytes[index + 1]) / 255, blue: Double(bytes[index + 2]) / 255)
        }
    }
}

extension ArtworkColor.RGB {
    /// Ton (0–1), doygunluk, parlaklık.
    nonisolated var hsb: (hue: Double, saturation: Double, brightness: Double) {
        let maxValue = max(red, green, blue)
        let minValue = min(red, green, blue)
        let delta = maxValue - minValue
        let saturation = maxValue == 0 ? 0 : delta / maxValue
        guard delta > 0 else { return (0, saturation, maxValue) }
        var hue: Double
        if maxValue == red {
            hue = (green - blue) / delta
        } else if maxValue == green {
            hue = 2 + (blue - red) / delta
        } else {
            hue = 4 + (red - green) / delta
        }
        hue /= 6
        if hue < 0 { hue += 1 }
        return (hue, saturation, maxValue)
    }

    /// Renkli mi: beyaz, siyah ve gri tonlu kapaklar `false`; onlarda Müzik'in kendi sarısı kullanılır.
    nonisolated var isColorful: Bool {
        let (_, saturation, brightness) = hsb
        return saturation >= 0.25 && brightness >= 0.25
    }

    /// Sekme çubuğundaki Müzik düğmesinin dairesi: kapağın tonu, diğer sekmelerin mat renkleri gibi yumuşatılmış.
    /// Parlaklık en fazla 0,8 (Müzik sarısı kadar): içindeki beyaz nota okunur kalır.
    var tabColor: Color {
        let (hue, saturation, brightness) = hsb
        return Color(hue: hue, saturation: min(max(saturation, 0.35), 0.65), brightness: min(max(brightness, 0.55), 0.8))
    }
}
