//
//  NotchGlow.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Çentiğin alt kenarından taşan ajan ışığı ("Point"). Renk ajanı, davranış durumu anlatır:
/// - bildirim (`trigger`): belirir, ~2 sn'de iki kez parlayıp söner;
/// - ajan seni bekliyor (`waitingColors`): bakana ya da cevaplanana kadar yavaşça yanıp söner; birden çok ajan
///   bekliyorsa her yanışta sıradakinin renginde.
/// Çentiğin siyah şekli üstte çizildiği için yukarı taşan kısım görünmez. Tıklamaları engellemez.
struct NotchGlow: View {
    let width: CGFloat
    let color: Color
    let trigger: Int
    /// Ayarlar'da seçilmekte olan renk; varken ışık sabit yanar.
    let previewColor: Color?
    let waitingColors: [Color]

    /// Bildirimin iki parlaması ve kısa bir ara.
    static let flashDuration: Duration = .seconds(2)

    var body: some View {
        ZStack(alignment: .top) {
            if !waitingColors.isEmpty {
                SlowPulse(lights: waitingColors.map { GlowLight(width: width, color: $0) })
                    .frame(width: GlowLight.size(width).width, height: GlowLight.size(width).height)
                    .transition(.opacity)
            }
            if let previewColor {
                GlowLight(width: width, color: previewColor)
                    .transition(.opacity)
            }
            GlowLight(width: width, color: color)
                .phaseAnimator([0.0, 1.0, 0.4, 1.0, 0.0], trigger: trigger) { content, phase in
                    content
                        .opacity(phase)
                        .scaleEffect(x: 0.92 + 0.08 * phase, y: 0.3 + 0.7 * phase, anchor: .top)
                } animation: { _ in
                    .easeInOut(duration: 0.4)
                }
        }
        .animation(.easeOut(duration: 0.3), value: waitingColors)
        .animation(.easeOut(duration: 0.3), value: previewColor == nil)
        .allowsHitTesting(false)
    }
}

/// Işığın kendisi. Sadece bulanık parıltı; keskin kenarlı dolgu/çizgi yok (kullanıcı "blok" gibi durduğu için istemedi).
/// İki katman: geniş yumuşak hale + kenara yakın daha parlak dar hale.
private struct GlowLight: View, Equatable {
    let width: CGFloat
    let color: Color

    private static let depth: CGFloat = 9

    static func size(_ width: CGFloat) -> CGSize {
        CGSize(width: width * 1.08, height: depth * 2.2)
    }

    /// Daire parçası (kullanıcı oval ya da yuvarlak köşeli şerit değil, daire istedi).
    private var edge: CircleSegment { CircleSegment() }

    var body: some View {
        ZStack(alignment: .top) {
            edge
                .fill(color)
                .frame(width: Self.size(width).width, height: Self.size(width).height)
                .blur(radius: 11)
            edge
                .fill(color.mix(with: .white, by: 0.3))
                .frame(width: width * 0.85, height: Self.depth)
                .blur(radius: 5)
                .opacity(0.9)
        }
        .compositingGroup()
    }
}

/// Işığı bir kez resme çizip saydamlığını Core Animation ile değiştirir: dakikalarca sürebilir, SwiftUI ile her karede
/// çizmek işlemciyi yorardı (`PlayingBars`'taki ölçüm).
private struct SlowPulse: NSViewRepresentable {
    let lights: [GlowLight]

    func makeNSView(context: Context) -> SlowPulseView { SlowPulseView() }

    func updateNSView(_ view: SlowPulseView, context: Context) {
        view.show(lights)
    }
}

private final class SlowPulseView: NSView {
    /// Bulanıklığın taşması için resmin çevresindeki boşluk.
    private static let margin: CGFloat = 44
    /// Bir yanıp sönmenin süresi.
    private static let period: CFTimeInterval = 3

    /// Renk başına bir katman; sırayla yanarlar.
    private var glows: [CALayer] = []
    private var lights: [GlowLight] = []

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        placeGlows()
    }

    private func placeGlows() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glows.forEach { $0.frame = bounds.insetBy(dx: -Self.margin, dy: -Self.margin) }
        CATransaction.commit()
    }

    func show(_ lights: [GlowLight]) {
        guard lights != self.lights else { return }
        self.lights = lights
        glows.forEach { $0.removeFromSuperlayer() }
        let start = CACurrentMediaTime()
        glows = lights.indices.map { index in
            let glow = CALayer()
            glow.opacity = 0
            glow.add(Self.pulse(turn: index, of: lights.count, start: start), forKey: "pulse")
            layer?.addSublayer(glow)
            return glow
        }
        placeGlows()
        // SwiftUI güncellemesinin içinde resim çizilmesin.
        Task { [weak self] in
            guard let self, self.lights == lights else { return }
            let scale = window?.backingScaleFactor ?? 2
            for (glow, light) in zip(glows, lights) {
                let renderer = ImageRenderer(content: light.padding(Self.margin))
                renderer.scale = scale
                glow.contentsScale = scale
                glow.contents = renderer.cgImage
            }
        }
    }

    /// Sırası gelince bir kez yanıp söner, öbürleri bitene kadar sönük bekler.
    private static func pulse(turn: Int, of count: Int, start: CFTimeInterval) -> CAAnimation {
        let pulse = CAKeyframeAnimation(keyPath: "opacity")
        pulse.values = [0, 1, 0, 0]
        pulse.keyTimes = [0, 0.5 / Double(count), 1 / Double(count), 1].map { NSNumber(value: $0) }
        pulse.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 3)
        pulse.duration = period * Double(count)
        pulse.repeatCount = .infinity
        pulse.beginTime = start + period * Double(turn)
        pulse.isRemovedOnCompletion = false
        return pulse
    }
}

/// Daire parçası: üst kenar kiriş, alt kenar çemberin yayı. Yarıçap genişlik ve yükseklikten hesaplanır
/// (kiriş = genişlik, yayın derinliği = yükseklik).
private struct CircleSegment: Shape {
    func path(in rect: CGRect) -> Path {
        let halfChord = rect.width / 2
        let depth = max(rect.height, 0.5)
        let radius = (halfChord * halfChord + depth * depth) / (2 * depth)
        let center = CGPoint(x: rect.midX, y: rect.maxY - radius)
        let start = atan2(rect.minY - center.y, rect.minX - center.x)
        let end = atan2(rect.minY - center.y, rect.maxX - center.x)
        var path = Path()
        let steps = 48
        for step in 0...steps {
            let angle = start + (end - start) * Double(step) / Double(steps)
            let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}
