//
//  MusicBackdrop.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Kapağın renginden soluk, kayan iki ışık (Müzik sekmesinde; şarkı çalarken ayara göre bütün sekmelerde).
/// Şarkı değişince renk yavaşça geçer; şarkı duraklayınca ışıklar olduğu yerde durur. Hareketli görünüm
/// kapalıysa hiç kaymaz. Hızı `MusicTempo` belirler (Sakin / Orta / Hızlı / Dinamik).
///
/// Core Animation ile (`PlayingBars` gibi): hareket bir kez kurulur, kareleri macOS'un çizim sunucusu üretir;
/// uygulama karelerde çalışmaz. Hız değişince hareket baştan kurulmaz, sadece katmanın saati hızlanır/yavaşlar
/// (ışık sıçramaz).
struct MusicBackdrop: NSViewRepresentable {
    let tint: ArtworkColor.RGB
    /// Kapağın ikinci rengi: soluk ışık bu renkte; yoksa iki ışık da aynı renk.
    let accent: ArtworkColor.RGB?
    let isPlaying: Bool
    /// Ayarlar › Müzik › Hareketli görünüm.
    let isAnimated: Bool
    /// `MusicTempo.rate` (1 = Orta).
    let rate: Double

    func makeNSView(context: Context) -> MusicBackdropView { MusicBackdropView() }

    func updateNSView(_ view: MusicBackdropView, context: Context) {
        view.setColors(main: tint, soft: accent ?? tint)
        view.setAnimated(isAnimated)
        view.setClock(moving: isPlaying, rate: rate)
    }

    static func dismantleNSView(_ view: MusicBackdropView, coordinator: ()) {
        MusicTempo.shared.lightDisappeared()
    }
}

final class MusicBackdropView: NSView {
    /// Güçlü ışık kapağın olduğu soldan sağa kayar; soluk olan ters yönde, farklı hızda (hareket tekrar etmiş gibi durmasın).
    private let main = CAGradientLayer()
    private let soft = CAGradientLayer()
    /// Orta hızda bir gidiş-dönüşün süresi; diğer hızlar bunu `MusicTempo.rate` ile çarpar.
    private static let durations: (main: CFTimeInterval, soft: CFTimeInterval) = (4, 6)

    private var laidOutSize: CGSize = .zero
    private var isAnimated = true
    /// Katmanın saatinin hızı (0: duraklatılmış).
    private var clockRate: Float = 1

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for light in [main, soft] {
            light.type = .radial
            light.startPoint = CGPoint(x: 0.5, y: 0.5)
            light.endPoint = CGPoint(x: 1, y: 1)
            layer?.addSublayer(light)
        }
        MusicTempo.shared.lightAppeared()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Koyu kapak renkleri siyah çentikte sönük kalıyordu (ör. Currents #3D3955): parlaklık en az bu değere çekilir,
    /// ton ve doygunluk aynı kalır. Aydınlatılmamış hâli `2169452`.
    private static let minimumBrightness = 0.65

    private static func lifted(_ tint: ArtworkColor.RGB) -> NSColor {
        let (hue, saturation, brightness) = tint.hsb
        return NSColor(hue: hue, saturation: saturation, brightness: max(brightness, minimumBrightness), alpha: 1)
    }

    func setColors(main mainTint: ArtworkColor.RGB, soft softTint: ArtworkColor.RGB) {
        let mainColor = Self.lifted(mainTint)
        let softColor = Self.lifted(softTint)
        // Renk değişimi yumuşak geçsin (katmanın kendi geçişi; 0,8 sn).
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.8)
        main.colors = [mainColor.withAlphaComponent(0.42).cgColor, mainColor.withAlphaComponent(0).cgColor]
        soft.colors = [softColor.withAlphaComponent(0.2).cgColor, softColor.withAlphaComponent(0).cgColor]
        CATransaction.commit()
    }

    /// Kapalıyken ışıklar ilk yerlerinde sabit durur.
    func setAnimated(_ animated: Bool) {
        guard animated != isAnimated else { return }
        isAnimated = animated
        if animated {
            startDrifts()
        } else {
            main.removeAnimation(forKey: "drift")
            soft.removeAnimation(forKey: "drift")
        }
    }

    /// Duraklayınca ışıklar olduğu yerde kalır, çalınca kaldığı yerden devam eder; hız değişince bulunduğu
    /// yerden yeni hızla sürer. Katman saati: yerel zaman = (şimdi − başlangıç) × hız + kayma. Kayma o anki
    /// yerel zamana, başlangıç şimdiye çekilince değişiklik anında konum aynı kalır.
    func setClock(moving: Bool, rate: Double) {
        let newRate = moving ? Float(rate) : 0
        guard newRate != clockRate, let layer else { return }
        let now = CACurrentMediaTime()
        let localTime = layer.convertTime(now, from: nil)
        layer.timeOffset = localTime
        layer.beginTime = now
        layer.speed = newRate
        clockRate = newRate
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
