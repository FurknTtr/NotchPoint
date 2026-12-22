//
//  GlowColorPanel.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Işık rengi için macOS'un renk paleti: sadece renk çemberi, opaklık yok.
/// SwiftUI'nin `ColorPicker`'ı kullanılmıyor: ona ikinci kez basınca paletle bağı kopuyor, palet açık kalıp
/// opaklığı gösteriyor ama seçilen renk gelmiyordu.
final class GlowColorPanel: NSObject {
    static let shared = GlowColorPanel()

    private var agent: CodingAgent?

    private lazy var panel: NSColorPanel = {
        // Palet oluşmadan önce verilmeli.
        NSColorPanel.setPickerMask(.wheelModeMask)
        let panel = NSColorPanel.shared
        panel.isContinuous = true
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged))
        let button = NSHostingView(rootView: LightButton { [weak self] in self?.lightUp() }.localizedRoot())
        button.frame.size = button.fittingSize
        panel.accessoryView = button
        return panel
    }()

    func show(for agent: CodingAgent) {
        self.agent = agent
        panel.mode = .wheel
        panel.showsAlpha = false
        panel.color = NSColor(agent.glowColor)
        panel.makeKeyAndOrderFront(nil)
    }

    func close(for agent: CodingAgent) {
        guard self.agent == agent else { return }
        self.agent = nil
        panel.close()
    }

    /// Rengi değiştirmeden bakmak için.
    private func lightUp() {
        if let agent { AgentInbox.shared.previewGlow(for: agent) }
    }

    @objc private func colorChanged() {
        // Palet açılırken aynı rengi geri gönderebiliyor; değişmediyse kaydetme (yoksa "Varsayılan" kendiliğinden
        // çıkıyordu). Marka rengine denk gelirse özel renk silinir.
        let color = Color(nsColor: panel.color)
        guard let agent, let hex = color.hexString, hex != agent.glowColor.hexString else { return }
        agent.setGlowColor(hex == agent.defaultGlowColor.hexString ? nil : color)
        AgentInbox.shared.previewGlow(for: agent)
    }
}

/// Paletin altındaki düğme.
private struct LightButton: View {
    let action: () -> Void

    var body: some View {
        Button(loc("Işığı yak"), action: action)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
    }
}
