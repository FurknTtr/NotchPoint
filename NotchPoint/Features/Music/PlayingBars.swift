//
//  PlayingBars.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Kapalı çentikteki "çalıyor" animasyonu: zıplayan üç çubuk. Duraklayınca durur.
///
/// Core Animation ile çizilir: animasyon bir kez tanımlanır, sonra kareleri macOS'un çizim
/// sunucusu üretir ve uygulama her karede hiç çalışmaz. Ölçüm (2026-12-02, 60 Hz ekran):
/// SwiftUI ile her karede yeniden çizmek sürekli ~%8 CPU yiyordu; animasyonsuz ~%0,1.
struct PlayingBars: NSViewRepresentable {
    let isPlaying: Bool

    func makeNSView(context: Context) -> PlayingBarsView { PlayingBarsView() }

    func updateNSView(_ view: PlayingBarsView, context: Context) {
        view.setPlaying(isPlaying)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PlayingBarsView, context: Context) -> CGSize? {
        PlayingBarsView.size
    }
}

final class PlayingBarsView: NSView {
    static let size = CGSize(width: 3 * 3 + 2 * 2, height: 14)

    private let barWidth: CGFloat = 3
    private let spacing: CGFloat = 2
    private let minHeight: CGFloat = 5
    private let maxHeight: CGFloat = 14
    /// Eski SwiftUI sürümündeki sin(t·hız + i·1,7) dalgasıyla aynı hız ve faz: yarım periyot = π / hız.
    private let speeds: [Double] = [5.1, 6.7, 4.3]
    private var bars: [CALayer] = []
    private var isPlaying = false

    init() {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        wantsLayer = true
        for index in 0..<3 {
            let bar = CALayer()
            bar.backgroundColor = NSColor.white.withAlphaComponent(0.85).cgColor
            bar.cornerRadius = barWidth / 2
            bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: 4)
            bar.position = CGPoint(x: CGFloat(index) * (barWidth + spacing) + barWidth / 2, y: maxHeight / 2)
            layer?.addSublayer(bar)
            bars.append(bar)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setPlaying(_ playing: Bool) {
        guard playing != isPlaying else { return }
        isPlaying = playing
        for (index, bar) in bars.enumerated() {
            bar.removeAllAnimations()
            guard playing else {
                bar.bounds.size.height = 4
                continue
            }
            let halfPeriod = .pi / speeds[index]
            let animation = CABasicAnimation(keyPath: "bounds.size.height")
            animation.fromValue = minHeight
            animation.toValue = maxHeight
            animation.duration = halfPeriod
            animation.autoreverses = true
            animation.repeatCount = .infinity
            // Sinüs gibi yumuşak dönüş.
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // Çubuklar aynı anda zıplamasın: faz farkı (i·1,7 radyan) zamana çevrilir.
            animation.timeOffset = Double(index) * 1.7 / speeds[index]
            bar.bounds.size.height = minHeight
            bar.add(animation, forKey: "bounce")
        }
    }
}
