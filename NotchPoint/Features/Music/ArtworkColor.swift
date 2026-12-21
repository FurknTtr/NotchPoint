//
//  ArtworkColor.swift
//  NotchPoint
//

import CoreGraphics
import SwiftUI

/// Kapaktan Müzik sekmesinin arka planına verilecek renk: kapak 12×12'ye küçültülür, canlı (doygun ve
/// parlak) noktalar daha ağır basacak şekilde ortalaması alınır. Gri bir kapakta sonuç gri kalır.
nonisolated enum ArtworkColor {
    struct RGB: Sendable, Equatable {
        let red, green, blue: Double
        var color: Color { Color(red: red, green: green, blue: blue) }
    }

    @concurrent
    static func vivid(from image: CGImage) async -> RGB? {
        let side = 12
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        var sum = (red: 0.0, green: 0.0, blue: 0.0, weight: 0.0)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let red = Double(pixels[index]) / 255
            let green = Double(pixels[index + 1]) / 255
            let blue = Double(pixels[index + 2]) / 255
            let maxValue = max(red, green, blue)
            let saturation = maxValue == 0 ? 0 : (maxValue - min(red, green, blue)) / maxValue
            // Canlı noktalar ağır basar; hepsi sönükse yine de küçük bir ağırlıkla sayılır.
            let weight = saturation * saturation * maxValue + 0.02
            sum.red += red * weight
            sum.green += green * weight
            sum.blue += blue * weight
            sum.weight += weight
        }
        guard sum.weight > 0 else { return nil }
        return RGB(red: sum.red / sum.weight, green: sum.green / sum.weight, blue: sum.blue / sum.weight)
    }
}
