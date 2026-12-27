//
//  CardPulse.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Uygulaması açılırken kartın üstünde yavaşça yanıp sönen renk. `PlayingBars` gibi Core Animation ile çizilir, uygulama
/// her karede çalışmaz. Dolu başlar: basıldığında kart zaten parlıyor, geçiş belli olmasın.
struct CardPulse: NSViewRepresentable {
    let tint: Color
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> CardPulseView { CardPulseView() }

    func updateNSView(_ view: CardPulseView, context: Context) {
        guard let layer = view.layer else { return }
        layer.backgroundColor = NSColor(tint).withAlphaComponent(0.22).cgColor
        layer.borderColor = NSColor(tint).withAlphaComponent(0.6).cgColor
        layer.borderWidth = 1
        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous
    }
}

final class CardPulseView: NSView {
    init() {
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Basışlar karta gitsin.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1
        pulse.toValue = 0
        pulse.duration = 0.8
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        pulse.isRemovedOnCompletion = false
        layer?.add(pulse, forKey: "pulse")
    }
}
