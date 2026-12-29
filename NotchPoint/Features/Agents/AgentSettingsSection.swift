//
//  AgentSettingsSection.swift
//  NotchPoint
//

import SwiftUI

/// Ayarlar › AI: bu Mac'te kurulu kodlama ajanları ve NotchPoint'e bağlama.
struct AgentSettingsSection: View {
    private let detector = AgentDetector.shared
    private let connections = AgentConnections.shared

    var body: some View {
        Section {
            if detector.found.isEmpty {
                Text(loc("Kurulu kodlama ajanı bulunamadı"))
                    .foregroundStyle(.secondary)
            }
            ForEach(detector.found) { found in
                AgentSettingsRow(found: found)
            }
            let connected = detector.found.map(\.agent).filter { connections.connected.contains($0) }
            if !connected.isEmpty {
                AccessibilityRow(agents: connected)
            }
        } header: {
            Text(loc("Kodlama ajanları"))
        } footer: {
            Text(loc("Claude, Gemini (Antigravity) veya ChatGPT (Codex) uygulaması kurulunca burada görünür. Bağlı ajanların onay istekleri ve bildirimleri AI sekmesinde çıkar."))
                .foregroundStyle(.secondary)
        }
        // Ayarlar'a her dönüşte yeniden bakılır (bağlantı dışarıdan kaldırılmış olabilir). Sadece `onAppear` yetmiyor:
        // kapatılan Ayarlar penceresi saklanıyor, yeniden açılınca `onAppear` gelmiyor.
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in refresh() }
    }

    private func refresh() {
        detector.refresh()
        connections.refresh()
    }
}

/// Erişilebilirlik izni; ne için istendiği (ajan ajan) yazıya basınca açılır.
private struct AccessibilityRow: View {
    let agents: [CodingAgent]
    private let access = AccessibilityAccess.shared
    @State private var showsDetails = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(loc("Ajan uygulamalarına yazma izni"))
                    Text(loc("NotchPoint, çentikte bir düğmeye bastığında ajanın penceresine senin yerine yazar ya da basar. Kendiliğinden hiçbir şey yapmaz."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if access.isTrusted {
                    Label(loc("İzin verildi"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Button(loc("İzin ver")) { access.request() }
                        .help(loc("Sistem Ayarları'nda açılan listede NotchPoint'i aç."))
                }
            }
            DisclosureLink(title: loc("Hangi özellikler bu izni ister?"), isExpanded: $showsDetails)
                .font(.callout)
            if showsDetails { details }
        }
        // İzin Sistem Ayarları'nda verilir; bu satır görünürken saniyede bir bakılır.
        .task {
            while !Task.isCancelled {
                access.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// Solda izinsiz çalışanlar, sağda izin verince gelenler. İzin açıkken de ayrı dursunlar: hepsi aynı tikle
    /// görününce her şey izin istiyor sanılıyordu.
    private var details: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 6) {
            GridRow {
                Text(loc("İzinsiz de çalışır"))
                Text(loc("İzin verince"))
            }
            .font(.caption)
            ForEach(agents) { agent in
                Divider()
                Text(verbatim: agent.name)
                    .font(.caption.weight(.semibold))
                GridRow {
                    column(agent.worksWithoutAccess, symbol: "checkmark", tint: .green)
                    column(agent.needsAccess,
                           symbol: access.isTrusted ? "lock.open.fill" : "lock.fill",
                           tint: access.isTrusted ? .green : .orange)
                }
            }
        }
    }

    private func column(_ items: [String], symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(items, id: \.self) { line($0, symbol: symbol, tint: tint) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ text: String, symbol: String, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 12)
            Text(text)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

private extension CodingAgent {
    /// Hook ile çalışanlar; hiçbir macOS izni gerekmez.
    var worksWithoutAccess: [String] {
        switch self {
        case .claudeCode: [
            loc("Bildirimleri ve son cevabı görüntüleme"),
            loc("Ajanın onay isteğini kabul etme / reddetme"),
            loc("Seçenekli soruları cevaplama"),
            loc("Oturumu ve planı açma"),
        ]
        case .antigravity: [loc("Bildirimleri ve son cevabı görüntüleme")]
        case .codex: [
            loc("Bildirimleri ve son cevabı görüntüleme"),
            loc("Doğru sohbeti açma"),
        ]
        }
    }

    /// Ajanın penceresine yazmayı ya da basmayı gerektirenler.
    var needsAccess: [String] {
        switch self {
        case .claudeCode: [loc("Yanıt yazma"), loc("Çalışan işi durdurma"), loc("İşi bitince sorduğu soruyu cevaplama")]
        case .antigravity: [
            loc("Yanıt yazma"),
            loc("Çalışan işi durdurma"),
            loc("Ajanın onay isteğini kabul etme / reddetme"),
            loc("Seçenekli soruları cevaplama"),
            loc("Doğru sohbeti açma"),
        ]
        case .codex: [
            loc("Yanıt yazma"),
            loc("Çalışan işi durdurma"),
            loc("Ajanın onay isteğini kabul etme / reddetme"),
        ]
        }
    }
}

/// Ajanın çentik ışığı rengi: renk seçici, varsayılana dön. Renk değiştikçe çentik önizleme olarak yanar,
/// o yüzden ayrı bir "Dene" düğmesi yok.
private struct GlowColorControls: View {
    let agent: CodingAgent

    var body: some View {
        // "Varsayılan" solda çıkar: renk kutusu yerinden oynamasın.
        HStack(spacing: 8) {
            if agent.hasCustomGlowColor {
                Button(loc("Varsayılan")) {
                    agent.setGlowColor(nil)
                    AgentInbox.shared.previewGlow(for: agent)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            }
            Button {
                GlowColorPanel.shared.show(for: agent)
            } label: {
                Capsule()
                    .fill(agent.glowColor)
                    .strokeBorder(.primary.opacity(0.2))
                    .frame(width: 34, height: 14)
                    .padding(3)
                    .background(Capsule().fill(.primary.opacity(0.1)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(loc("Işık rengi"))
            .help(loc("Bu ajan seslenince çentiğin yanacağı renk. Seçtikçe çentik o renkte yanar."))
        }
        .font(.callout)
        .controlSize(.small)
        // Ajanın bağlantısı kesilince, sayfa değişince ya da Ayarlar kapanınca palet ortada kalmasın.
        .onDisappear { GlowColorPanel.shared.close(for: agent) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            if (note.object as? NSWindow)?.identifier?.rawValue.contains("Settings_window") == true {
                GlowColorPanel.shared.close(for: agent)
            }
        }
    }
}

/// Codex yeni hook'ları kullanıcı kendisinde onaylayana kadar çalıştırmıyor; onay görülene kadar hatırlatılır.
private struct CodexTrustHint: View {
    @Environment(\.colorScheme) private var colorScheme

    /// Sarı yazı açık görünümde okunmuyor.
    private var tint: Color { colorScheme == .dark ? .yellow : .orange }

    var body: some View {
        HStack(spacing: 12) {
            Text(loc("Son bir adım: ChatGPT ayarlarında Kodlama › Hook'lar sayfasını açıp NotchPoint'in hook'larını onayla."))
                .font(.caption)
                .foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                // Uygulama doğrudan Hook'lar sayfasını açan bir adres tanımıyor (izinli bölümler listesinde yok).
                if let url = URL(string: "codex://settings") { NSWorkspace.shared.open(url) }
            } label: {
                HStack(spacing: 4) {
                    Text(loc("ChatGPT ayarlarını aç"))
                    Image(systemName: "arrow.up.right")
                }
            }
            .font(.caption)
            .controlSize(.small)
            .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(tint.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(tint.opacity(0.25)))
    }
}

private struct AgentSettingsRow: View {
    let found: FoundAgent
    private let connections = AgentConnections.shared

    private var appNames: String {
        found.apps.map(\.name).formatted(.list(type: .and).locale(AppLanguage.current.locale))
    }

    private var isConnected: Bool { connections.connected.contains(found.agent) }
    private static let iconSize: CGFloat = 32
    private static let spacing: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: Self.spacing) {
                Group {
                    if let icon = found.apps.first?.icon {
                        Image(nsImage: icon).resizable()
                    } else {
                        Color.clear
                    }
                }
                .frame(width: Self.iconSize, height: Self.iconSize)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(verbatim: found.agent.name)
                        if isConnected {
                            Circle()
                                .fill(.green)
                                .frame(width: 6, height: 6)
                                .help(loc("Bağlı"))
                                .accessibilityLabel(loc("Bağlı"))
                        }
                    }
                    Text(loc("\(appNames) uygulamasında"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                controls
            }

            // Sadece gerektiğinde, adın hizasından başlar.
            Group {
                if let error = connections.errors[found.agent] {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if found.agent == .codex, isConnected, !AppSettings.shared.codexHooksConfirmed {
                    CodexTrustHint()
                }
            }
            .padding(.leading, Self.iconSize + Self.spacing)
        }
    }

    private var connectHelp: String {
        switch found.agent {
        case .claudeCode: loc("Claude Code'un ayar dosyasına (~/.claude/settings.json) NotchPoint'in hook'larını ekler")
        case .antigravity: loc("Antigravity'nin hook ayarına (~/.gemini/config/hooks.json) NotchPoint'i ekler")
        case .codex: loc("Codex'in hook ayarına (~/.codex/hooks.json) NotchPoint'i ekler")
        }
    }

    /// Bağla: ajanın ayar dosyasına NotchPoint köprüsünü yazar (`AgentConnections`). Kes: geri siler.
    /// Bağlı olmayan ajan çentiği yakmaz, rengi de görünmez.
    @ViewBuilder
    private var controls: some View {
        if isConnected {
            HStack(spacing: 14) {
                GlowColorControls(agent: found.agent)
                Button(loc("Kes")) { connections.setConnected(false, agent: found.agent) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
        } else {
            Button(loc("Bağla")) { connections.setConnected(true, agent: found.agent) }
                .help(connectHelp)
        }
    }
}
