//
//  MusicBackdrop.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Müzik sekmesinin arkasında kapağın renginden soluk, yavaşça kayan iki ışık. Şarkı değişince renk yavaşça
/// geçer; şarkı duraklayınca ışıklar olduğu yerde durur. "Hareketli görünüm" kapalıysa ışıklar hiç kaymaz.
///
/// Core Animation ile (`PlayingBars` gibi): hareket bir kez kurulur, kareleri macOS'un çizim sunucusu üretir;
/// uygulama karelerde çalışmaz. Sadece panel açıkken ve Müzik sekmesindeyken ekranda.
struct MusicBackdrop: NSViewRepresentable {
    let tint: ArtworkColor.RGB
    let isPlaying: Bool
    /// Ayarlar › Genel › Hareketli görünüm.
    let isAnimated: Bool

    func makeNSView(context: Context) -> MusicBackdropView { MusicBackdropView() }

    func updateNSView(_ view: MusicBackdropView, context: Context) {
        view.setTint(tint)
        view.setAnimated(isAnimated)
        view.setMoving(isPlaying)
    }
}

final class MusicBackdropView: NSView {
    /// Güçlü ışık kapağın olduğu soldan sağa kayar; soluk olan ters yönde, farklı hızda (hareket tekrar etmiş gibi durmasın).
    private let main = CAGradientLayer()
    private let soft = CAGradientLayer()
    /// Bir gidiş-dönüşün süresi (güçlü ışık, soluk ışık). Denenenler: sakin 9 / 13 sn (göz yormaz ama yavaş
    /// bulundu), orta 4 / 6 sn (kullanıcının gözüne daha iyi geldi), hızlı 2,5 / 4 sn (şimdi deneniyor).
    private static let calmDurations: (main: CFTimeInterval, soft: CFTimeInterval) = (9, 13)
    private static let mediumDurations: (main: CFTimeInterval, soft: CFTimeInterval) = (4, 6)
    private static let fastDurations: (main: CFTimeInterval, soft: CFTimeInterval) = (2.5, 4)
    private static let durations = fastDurations

    private var laidOutSize: CGSize = .zero
    private var isMoving = true
    private var isAnimated = true

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for light in [main, soft] {
            light.type = .radial
            light.startPoint = CGPoint(x: 0.5, y: 0.5)
            light.endPoint = CGPoint(x: 1, y: 1)
            layer?.addSublayer(light)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setTint(_ tint: ArtworkColor.RGB) {
        let color = NSColor(red: tint.red, green: tint.green, blue: tint.blue, alpha: 1)
        // Renk değişimi yumuşak geçsin (katmanın kendi geçişi; 0,8 sn).
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.8)
        main.colors = [color.withAlphaComponent(0.42).cgColor, color.withAlphaComponent(0).cgColor]
        soft.colors = [color.withAlphaComponent(0.2).cgColor, color.withAlphaComponent(0).cgColor]
        CATransaction.commit()
    }

    /// Kapalıyken ışıklar ilk yerlerinde sabit durur.
    func setAnimated(_ animated: Bool) {
        guard animated != isAnimated else { return }
        isAnimated = animated
        if animated {
            startDrifts()
        } else {
            setMoving(true)  // Duraklatılmışsa saati normale döndür.
            main.removeAnimation(forKey: "drift")
            soft.removeAnimation(forKey: "drift")
        }
    }

    /// Duraklayınca ışıklar olduğu yerde kalır, çalınca kaldığı yerden devam eder.
    func setMoving(_ moving: Bool) {
        let moving = moving || !isAnimated
        guard moving != isMoving, let layer else { return }
        isMoving = moving
        if moving {
            let pausedAt = layer.timeOffset
            layer.speed = 1
            layer.timeOffset = 0
            layer.beginTime = 0
            layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - pausedAt
        } else {
            layer.timeOffset = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.speed = 0
        }
    }

    override func layout() {
        super.layout()
        guard bounds.size != laidOutSize, bounds.width > 0 else { return }
        laidOutSize = bounds.size
        let (width, height) = (bounds.width, bounds.height)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Katman koordinatları alttan yukarı: güçlü ışık ortanın biraz üstünde, soluk olan sağ altta.
        main.bounds = CGRect(x: 0, y: 0, width: width * 1.0, height: height * 2.2)
        main.position = CGPoint(x: width * 0.15, y: height * 0.45)
        soft.bounds = CGRect(x: 0, y: 0, width: width * 0.8, height: height * 1.8)
        soft.position = CGPoint(x: width * 0.85, y: height * 0.1)
        CATransaction.commit()
        if isAnimated { startDrifts() }
    }

    private func startDrifts() {
        guard laidOutSize != .zero else { return }
        let (width, height) = (laidOutSize.width, laidOutSize.height)
        drift(main, to: CGPoint(x: width * 0.55, y: height * 0.55), duration: Self.durations.main)
        drift(soft, to: CGPoint(x: width * 0.4, y: height * 0.3), duration: Self.durations.soft)
    }

    private func drift(_ light: CALayer, to target: CGPoint, duration: CFTimeInterval) {
        let animation = CABasicAnimation(keyPath: "position")
        animation.fromValue = light.position
        animation.toValue = target
        animation.duration = duration
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        light.add(animation, forKey: "drift")
    }
}
