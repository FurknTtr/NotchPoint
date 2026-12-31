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

    /// Ton çemberi 12 dilime bölünür (yakın tonlar bir renk sayılsın diye); ikinci rengin tonu ana renkten gözle
    /// ayırt edilecek kadar farklı olmalı (`toneDifference`) ve renkli noktaların en az %15'ini oluşturmalı.
    /// Önce çemberdeki uzaklığa bakılıyordu (2 dilim, sonra 30°): 30° arayla iki yeşil aynı görünüyor, turkuaz ile mavi
    /// ise bariz farklı. 0,08: iki yeşil (100° ve 130°) 0,03, kırmızı ile turuncu (5° ve 40°) 0,135.
    private static let hueSlices = 12
    private static let minimumToneDifference = 0.08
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

        let second = slices
            .filter { $0.weight >= colorfulWeight * minimumShare }
            .map { (color: RGB(red: $0.red / $0.weight, green: $0.green / $0.weight, blue: $0.blue / $0.weight), weight: $0.weight) }
            .filter { toneDifference($0.color, main) >= minimumToneDifference }
            .max { $0.weight < $1.weight }
        return Palette(main: main, second: second?.color)
    }

    /// İki rengin tonu göze ne kadar farklı görünüyor (OKLab). Sadece ton: aynı rengin açığı ile koyusu, solgunu ile
    /// canlısı 0'a yakın çıkar.
    private static func toneDifference(_ first: RGB, _ second: RGB) -> Double {
        let (one, two) = (first.oklabTone, second.oklabTone)
        let distance = hypot(one.a - two.a, one.b - two.b)
        let vividness = hypot(one.a, one.b) - hypot(two.a, two.b)
        return max(distance * distance - vividness * vividness, 0).squareRoot()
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

    /// OKLab'in renk eksenleri (`a` yeşil–kırmızı, `b` mavi–sarı; Björn Ottosson, bottosson.github.io/posts/oklab).
    /// Renk önce aynı parlaklığa (0,8) getirilir: koyu kapaklarda renkler birbirine yakın çıkmasın.
    nonisolated fileprivate var oklabTone: (a: Double, b: Double) {
        let scale = 0.8 / max(red, green, blue, 0.001)
        func linear(_ value: Double) -> Double {
            let value = value * scale
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let (r, g, b) = (linear(red), linear(green), linear(blue))
        let long = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let medium = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let short = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (1.9779984951 * long - 2.4285922050 * medium + 0.4505937099 * short,
                0.0259040371 * long + 0.7827717662 * medium - 0.8086757660 * short)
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
