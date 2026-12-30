//
//  MusicBackdrop.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Kapağın renginden soluk, akan ışıklar (Müzik sekmesinde; şarkı çalarken ayara göre bütün sekmelerde).
/// İki renk DNA sarmalının iki kolunda aynı anda ters yönlere akar; bir kenara giren ışık aynı anda öbür
/// kenardan çıkar (`HelixPath`).
/// Şarkı değişince renk yavaşça geçer; şarkı duraklayınca ışıklar olduğu yerde durur. Hareketli görünüm
/// kapalıysa hiç kaymaz. Hızı `MusicTempo` belirler (Sakin / Orta / Hızlı / Dinamik).
///
/// Core Animation ile (`PlayingBars` gibi): hareket bir kez kurulur, kareleri macOS'un çizim sunucusu üretir;
/// uygulama karelerde çalışmaz. Hız değişince hareket baştan kurulmaz, sadece katmanın saati hızlanır/yavaşlar
/// (ışık sıçramaz).
struct MusicBackdrop: NSViewRepresentable {
    let tint: ArtworkColor.RGB
    /// Kapağın ikinci rengi: ikinci ışık bu renkte; yoksa iki ışık da aynı renk.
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
    /// Ana renk soldan sağa, ikinci renk sağdan sola akar. Her renkten iki katman, aralarında
    /// bir panel genişliği: biri kenara girdiği kadar öbürü karşı kenardan çıkar.
    private let main = [CAGradientLayer(), CAGradientLayer()]
    private let soft = [CAGradientLayer(), CAGradientLayer()]

    /// Işıkların kökteki gücü. Eşit: 0,42'ye 0,2 iken ikinci renk seçilmiyor, ana renk daha hızlı gidiyor gibi duruyordu.
    private static let mainStrength = 0.38
    private static let softStrength = 0.38

    private var laidOutSize: CGSize = .zero
    private var isAnimated = true
    /// Katmanın saatinin hızı (0: duraklatılmış).
    private var clockRate: Float = 1

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for light in main + soft {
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
        for light in main {
            light.colors = [mainColor.withAlphaComponent(Self.mainStrength).cgColor, mainColor.withAlphaComponent(0).cgColor]
        }
        for light in soft {
            light.colors = [softColor.withAlphaComponent(Self.softStrength).cgColor, softColor.withAlphaComponent(0).cgColor]
        }
        CATransaction.commit()
    }

    /// Kapalıyken ışıklar sabit durur.
    func setAnimated(_ animated: Bool) {
        guard animated != isAnimated else { return }
        isAnimated = animated
        updateMotion()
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
        // Katman koordinatları alttan yukarı. Konumlar hareketsiz hâl için: ana renk ortanın biraz altında solda,
        // ikinci renk sağ altta. Hareket varken yeri `HelixPath` belirler.
        for light in main {
            light.bounds = CGRect(x: 0, y: 0, width: width * 1.0, height: height * 2.2)
            light.position = CGPoint(x: width * 0.15, y: height * 0.45)
        }
        for light in soft {
            light.bounds = CGRect(x: 0, y: 0, width: width * 0.8, height: height * 1.8)
            light.position = CGPoint(x: width * 0.85, y: height * 0.1)
        }
        CATransaction.commit()
        updateMotion()
    }

    private func updateMotion() {
        guard laidOutSize != .zero else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Hareketsizken aynı rengin iki katmanı üst üste binip parlamasın.
        main[1].isHidden = !isAnimated
        soft[1].isHidden = !isAnimated
        for (index, offset) in [0, 0.5].enumerated() {
            if isAnimated {
                flow(main[index], along: HelixPath(strand: .rightward, offset: offset))
                // 0,25: ana renk kenardayken ikinci renk ortada (ve tersi). İkisi kenara aynı anda varınca panelin tam
                // ortası sürenin dörtte birinde karanlık kalıyordu; şimdi karanlık ara ara sağın ya da solun ortasında.
                flow(soft[index], along: HelixPath(strand: .leftward, offset: offset + 0.25))
            } else {
                main[index].removeAnimation(forKey: "flow")
                soft[index].removeAnimation(forKey: "flow")
            }
        }
        CATransaction.commit()
    }

    private func flow(_ light: CALayer, along path: HelixPath) {
        let frames = path.keyframes()
        let animation = CAKeyframeAnimation(keyPath: "position")
        animation.values = frames.map { CGPoint(x: $0.point.x * laidOutSize.width, y: $0.point.y * laidOutSize.height) }
        animation.keyTimes = frames.map { NSNumber(value: $0.time) }
        animation.calculationMode = .linear
        animation.duration = HelixPath.loopDuration
        animation.repeatCount = .infinity
        animation.timeOffset = path.offset * HelixPath.passDuration
        // Sabit başlangıç: panel boyutu değişince hareket yeniden kurulur ama ışık bulunduğu yerden sürer
        // (0 "şimdi" demek, her seferinde baştan başlatırdı).
        animation.beginTime = 1
        light.add(animation, forKey: "flow")
    }
}

/// Bir ışığın yolu: yan duran bir DNA sarmalının iki kolundan biri. Elle çizilmiş gibi hafif yamuk: kıvrımların
/// yüksekliği ve aralığı eşit değil, ekseni eğilip bükülür; şekli zamanla değişir, ışık her geçişte biraz başka yol çizer.
private struct HelixPath {
    enum Strand { case rightward, leftward }

    let strand: Strand
    /// Yolun neresinden başladığı (0–1, bir geçişin payı).
    let offset: Double

    /// Orta hızda bir katmanın bir kenarın dışından öbürünün dışına geçişi (yolun yarısı panelin içinde).
    /// Diğer hızlar bunu `MusicTempo.rate` ile çarpar.
    static let passDuration: CFTimeInterval = 16
    /// Bu kadar geçişte bir şekil başa döner.
    private static let passes = 6
    static let loopDuration = passDuration * Double(passes)
    private static let samplesPerPass = 80

    /// Zaman (döngünün payı) ve ışığın yeri (panelin payı).
    func keyframes() -> [(time: Double, point: CGPoint)] {
        var frames: [(time: Double, point: CGPoint)] = []
        for pass in 0..<Self.passes {
            // Geçişin son karesi ile sonrakinin ilk karesi aynı anda: ışık panelin dışında bir anda öbür kenara döner.
            for sample in 0...Self.samplesPerPass {
                let progress = Double(sample) / Double(Self.samplesPerPass)
                let time = (Double(pass) + progress) / Double(Self.passes)
                // Işık panel kadar geniş: yarım panel dışarıda başlayıp bitince kenarda hiç görünmez.
                let travelled = -0.5 + 2 * progress
                let x = strand == .rightward ? travelled : 1 - travelled
                frames.append((time, CGPoint(x: x, y: height(at: x, loop: time - offset / Double(Self.passes)))))
            }
        }
        return frames
    }

    /// Sarmalın kolunun yüksekliği. `loop`: şeklin döngüsünün neresinde (0–1); hep tam sayıyla çarpılır, yoksa döngü
    /// başa dönerken ışık sıçrar.
    private func height(at x: Double, loop: Double) -> Double {
        // `x` de hep tam sayıyla çarpılır: sarmal iki kenarda aynı yükseklikte, ışık girdiği yükseklikten çıkar.
        // 0,25: iki renk sağın ve solun ortasında karşılaşır, orada biri kıvrımın üstünde, öbürü altındadır.
        let turn = 2 * x + 0.25 + 0.06 * Self.wave(x + 3 * loop) + 0.03 * Self.wave(2 * x - 4 * loop)
        let swing = 0.32 + 0.08 * Self.wave(x + 3 * loop) + 0.04 * Self.wave(2 * x - 5 * loop)
        let axis = 0.48 - 0.05 * Self.wave(x - 3 * loop)
        return axis + (strand == .rightward ? -swing : swing) * Self.wave(turn)
    }

    /// `turns` tur sonraki sinüs.
    private static func wave(_ turns: Double) -> Double { sin(turns * 2 * .pi) }
}
