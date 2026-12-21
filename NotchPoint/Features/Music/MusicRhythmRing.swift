//
//  MusicRhythmRing.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Müzik çalarken sekme çubuğundaki Müzik düğmesinin çevresindeki çember.
///
/// Hareketli görünüm açıkken hoparlör zarı gibi titreşir: çizgi boyunca küçük dalgalar dolaşır, şiddeti sese
/// benzer şekilde düzensiz artıp azalır (sesi dinlemiyor; o izin isterdi). Müzik seçili değilken kapak renginde
/// tek dalga; seçiliyken üstte beyaz, altta kapak renginde iki dalga, farklı ritimde birbirinin içinden geçer.
/// Hareketli görünüm kapalıyken sabit, tek çizgi.
///
/// Core Animation ile (`PlayingBars` gibi): hazır çizilmiş dalgalı çemberler arasında geçişi macOS'un çizim
/// sunucusu yapar, uygulama karelerde çalışmaz.
struct MusicRhythmRing: NSViewRepresentable {
    /// Kapağın rengi; yoksa ya da renksizse Müzik'in sarısı.
    let tint: ArtworkColor.RGB?
    /// Müzik sekmesi seçili: üstteki dalga seçili çerçevenin beyazı.
    var isWhite = false
    /// Ayarlar › Müzik › Hareketli görünüm.
    var isAnimated = true

    func makeNSView(context: Context) -> MusicRhythmRingView { MusicRhythmRingView() }

    func updateNSView(_ view: MusicRhythmRingView, context: Context) {
        view.update(tint: tint, white: isWhite, animated: isAnimated)
    }
}

final class MusicRhythmRingView: NSView {
    /// Dalgaların çizgiden taşabileceği pay (çember düğmeden bu kadar dışarıda başlar).
    static let wobbleRoom: CGFloat = 2

    /// Üstteki çizgi: tek dalgada kapak renginde, seçiliyken beyaz.
    private let ring = CAShapeLayer()
    /// Seçiliyken beyazın altındaki kapak renginde ikinci dalga.
    private let echo = CAShapeLayer()

    private var builtRect: CGRect = .zero
    private var isAnimated = true
    private var isWhite = false

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for line in [echo, ring] {
            line.fillColor = nil
            line.lineWidth = 1.5
            layer?.addSublayer(line)
        }
        echo.isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func update(tint: ArtworkColor.RGB?, white: Bool, animated: Bool) {
        let cover = Self.visibleColor(for: tint)
        ring.strokeColor = white ? NSColor.white.withAlphaComponent(0.9).cgColor : cover.cgColor
        echo.strokeColor = cover.withAlphaComponent(0.85).cgColor
        echo.isHidden = !(white && animated)
        guard white != isWhite || animated != isAnimated else { return }
        isWhite = white
        isAnimated = animated
        builtRect = .zero  // Yollar baştan kurulsun.
        needsLayout = true
    }

    /// Siyah çentikte seçilsin diye koyu kapak renkleri aydınlatılır, çok doygun olanlar biraz yumuşatılır.
    /// Renksiz (beyaz, siyah, gri) kapaklarda Müzik'in sarısı.
    private static func visibleColor(for tint: ArtworkColor.RGB?) -> NSColor {
        let color = tint.flatMap { $0.isColorful ? NSColor(red: $0.red, green: $0.green, blue: $0.blue, alpha: 1) : nil }
            ?? NSColor(Color.softYellow)
        var (hue, saturation, brightness, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        color.usingColorSpace(.deviceRGB)?.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return NSColor(hue: hue, saturation: min(saturation, 0.75), brightness: max(brightness, 0.8), alpha: 1)
    }

    override func layout() {
        super.layout()
        let rect = bounds.insetBy(dx: Self.wobbleRoom, dy: Self.wobbleRoom)
        guard rect.width > rect.height, rect != builtRect else { return }
        builtRect = rect

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for line in [ring, echo] {
            line.frame = bounds
            line.removeAllAnimations()
        }
        let plain = CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2, transform: nil)
        ring.path = plain
        echo.path = plain
        CATransaction.commit()

        guard isAnimated else { return }
        vibrate(ring, in: rect, amplitudes: [0.5, 1.4, 0.9, 0.6, 1.2, 0.7, 1.5, 1.0, 0.5, 1.1, 0.8, 0.5],
                phaseStep: 0.9, duration: 1.4)
        if isWhite {
            // Kapak rengindeki dalga biraz dışarıda, daha geniş ve başka hızda: beyazın içinden geçip görünür.
            vibrate(echo, in: rect.insetBy(dx: -0.8, dy: -0.8), amplitudes: [1.2, 0.6, 1.6, 0.9, 0.5, 1.4, 0.8, 1.7, 0.6, 1.1],
                    phaseStep: -1.3, duration: 1.1)
        }
    }

    // MARK: - Titreşim

    /// Her karede dalganın şiddeti (pt) ve kayması farklı; şiddetler bir müzik vuruşu gibi düzensiz.
    private func vibrate(_ line: CAShapeLayer, in rect: CGRect, amplitudes: [CGFloat], phaseStep: CGFloat,
                         duration: CFTimeInterval) {
        let paths = amplitudes.enumerated().map { index, amplitude in
            Self.wobblyCapsule(in: rect, amplitude: amplitude, phase: CGFloat(index) * phaseStep)
        }
        let animation = CAKeyframeAnimation(keyPath: "path")
        animation.values = paths + [paths[0]]
        animation.duration = duration
        animation.repeatCount = .infinity
        animation.calculationMode = .cubic
        line.add(animation, forKey: "vibrate")
    }

    /// Kapsül çevresinde eşit aralıklı noktalar, her biri dışa doğru (normal yönünde) dalga kadar itilir.
    /// Dalga sayıları tam sayı: çember kapanırken ek yeri görünmez. Her yol aynı sayıda nokta (aralarında geçiş için).
    private static func wobblyCapsule(in rect: CGRect, amplitude: CGFloat, phase: CGFloat) -> CGPath {
        let radius = rect.height / 2
        let straight = rect.width - rect.height
        let perimeter = 2 * straight + 2 * .pi * radius
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let count = 140
        let path = CGMutablePath()
        for step in 0..<count {
            let distance = perimeter * CGFloat(step) / CGFloat(count)
            let (point, normal) = capsulePoint(at: distance, straight: straight, radius: radius, center: center)
            let angle = 2 * .pi * distance / perimeter
            let wave = 0.6 * sin(7 * angle + phase) + 0.4 * sin(11 * angle - phase * 1.7)
            let pushed = CGPoint(x: point.x + normal.dx * wave * amplitude, y: point.y + normal.dy * wave * amplitude)
            step == 0 ? path.move(to: pushed) : path.addLine(to: pushed)
        }
        path.closeSubpath()
        return path
    }

    private static func capsulePoint(at distance: CGFloat, straight: CGFloat, radius: CGFloat,
                                     center: CGPoint) -> (CGPoint, CGVector) {
        let half = straight / 2
        let arc = CGFloat.pi * radius
        var rest = distance
        if rest < straight {  // üst kenar, soldan sağa
            return (CGPoint(x: center.x - half + rest, y: center.y + radius), CGVector(dx: 0, dy: 1))
        }
        rest -= straight
        if rest < arc {  // sağ yarım daire, yukarıdan aşağı
            let angle = .pi / 2 - rest / radius
            return (CGPoint(x: center.x + half + radius * cos(angle), y: center.y + radius * sin(angle)),
                    CGVector(dx: cos(angle), dy: sin(angle)))
        }
        rest -= arc
        if rest < straight {  // alt kenar, sağdan sola
            return (CGPoint(x: center.x + half - rest, y: center.y - radius), CGVector(dx: 0, dy: -1))
        }
        rest -= straight
        let angle = -.pi / 2 - rest / radius  // sol yarım daire, aşağıdan yukarı
        return (CGPoint(x: center.x - half + radius * cos(angle), y: center.y + radius * sin(angle)),
                CGVector(dx: cos(angle), dy: sin(angle)))
    }
}
