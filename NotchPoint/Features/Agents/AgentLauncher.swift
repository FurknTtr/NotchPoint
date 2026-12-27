//
//  AgentLauncher.swift
//  NotchPoint
//

import SwiftUI

/// AI sekmesinde bildirim yokken: bağlı ajanların uygulama kartları. Basınca uygulama açılır ya da öne gelir.
struct AgentLauncher: View {
    let agents: [FoundAgent]

    var body: some View {
        VStack(spacing: 16) {
            Text(loc("Hemen çalışmaya başla"))
                .font(.headline)
                .foregroundStyle(.white.opacity(0.8))
            HStack(spacing: 12) {
                ForEach(agents) { found in
                    if let app = found.apps.first {
                        AgentAppCard(app: app, tint: found.agent.glowColor)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// İmleç gelince ajanın kendi renginde parlar. Basınca: uygulama açıksa panel hemen kapanır; kapalıysa kart yanıp
/// söner, uygulama açılınca panel kapanır.
private struct AgentAppCard: View {
    let app: FoundAgent.HostApp
    let tint: Color
    @State private var isHovered = false
    @State private var isRunning = false
    /// Karta basıldı, uygulamanın açılması bekleniyor.
    @State private var isOpening = false

    private static let cornerRadius: CGFloat = 10
    private var glows: Bool { isHovered && !isOpening }

    var body: some View {
        Button(action: open) {
            VStack(spacing: 8) {
                Image(nsImage: app.icon)
                    .resizable()
                    .frame(width: 48, height: 48)
                VStack(spacing: 2) {
                    Text(verbatim: app.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(isHovered ? 1 : 0.8))
                        .lineLimit(1)
                    actionLabel
                }
            }
            .padding(.horizontal, 8)
            .frame(width: 120, height: 118)
            .background {
                if isOpening { CardPulse(tint: tint, cornerRadius: Self.cornerRadius) }
            }
            .background(RoundedRectangle(cornerRadius: Self.cornerRadius).fill(glows ? tint.opacity(0.22) : .white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: Self.cornerRadius).strokeBorder(tint.opacity(glows ? 0.6 : 0)))
            .contentShape(RoundedRectangle(cornerRadius: Self.cornerRadius))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .onAppear {
            isRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty
        }
        // Sistem olayları; sürekli sorgulama yok.
        .onReceive(Self.events.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { update($0, isRunning: true) }
        .onReceive(Self.events.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { update($0, isRunning: false) }
    }

    private static let events = NSWorkspace.shared.notificationCenter

    /// Basınca ne olacağı (uygulama kapalıysa açılır, açıksa ona geçilir) ya da açılmakta olduğu.
    private var actionLabel: some View {
        HStack(spacing: 3) {
            Text(isOpening ? loc("Açılıyor…") : isRunning ? loc("Geç") : loc("Aç"))
            if isRunning, !isOpening {
                Image(systemName: "arrow.right")
                    .font(.system(size: 8, weight: .semibold))
                    .accessibilityHidden(true)
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(.white.opacity(0.5))
    }

    private func update(_ notification: Notification, isRunning: Bool) {
        let changed = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        guard changed?.bundleIdentifier == app.bundleID else { return }
        self.isRunning = isRunning
        // Açılırken çöken uygulama da buraya düşer ("kapandı"); yazı "Aç"a döner, panel açık kalır.
        if isOpening, isRunning { PanelHold.closeNow() }
        isOpening = false
    }

    private func open() {
        guard !isOpening else { return }
        if isRunning { PanelHold.closeNow() } else { isOpening = true }
        Task {
            do {
                // Açık uygulamada da `activate()` yerine bu: penceresi kapatılmışsa uygulama penceresini yeniden açsın.
                // İşlem başlar başlamaz döner (ölçüldü); açıldığını `didLaunch` bildirimi söyler.
                _ = try await NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
            } catch {
                isOpening = false
            }
        }
    }
}
