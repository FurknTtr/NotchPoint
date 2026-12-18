//
//  AgentSettingsSection.swift
//  NotchPoint
//

import SwiftUI

/// Ayarlar › AI: bu Mac'te kurulu kodlama ajanları ve NotchPoint'e bağlama.
struct AgentSettingsSection: View {
    private let detector = AgentDetector.shared
    private let inbox = AgentInbox.shared

    var body: some View {
        Section {
            if detector.found.isEmpty {
                Text(loc("Kurulu kodlama ajanı bulunamadı"))
                    .foregroundStyle(.secondary)
            }
            ForEach(detector.found) { found in
                AgentSettingsRow(found: found)
            }
            if detector.found.contains(where: { inbox.connected.contains($0.agent) }) {
                AccessibilityRow()
            }
        } header: {
            Text(loc("Kodlama ajanları"))
        } footer: {
            Text(loc("Claude, Gemini (Antigravity) veya ChatGPT (Codex) uygulaması kurulunca burada görünür. Bağlı ajanların onay istekleri ve bildirimleri AI sekmesinde çıkar."))
                .foregroundStyle(.secondary)
        }
        // Ayarlar her açıldığında yeniden bakılır: uygulama kurulup silinmiş, bağlantı dışarıdan kaldırılmış olabilir.
        .onAppear {
            detector.refresh()
            inbox.refreshConnection()
        }
    }
}

/// Çentikten mesaj yazmak ve Gemini'nin onay sorusuna cevap vermek için Erişilebilirlik izni. Claude'un izin
/// istekleri ve soruları bunsuz da cevaplanır (hook ile).
private struct AccessibilityRow: View {
    private let access = AccessibilityAccess.shared

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(loc("Çentikten yanıt yaz"))
                Text(loc("İzin verilince ajanlara çentikten mesaj yazabilir, Gemini'nin onay sorularını cevaplayabilirsin. Claude'un izin istekleri bu izin olmadan da çalışır. Sistem Ayarları'nda açılan listede NotchPoint'i aç."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if access.isTrusted {
                Label(loc("İzin verildi"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Button(loc("İzin ver")) { access.request() }
            }
        }
        // İzin Sistem Ayarları'nda verilir; bu satır görünürken saniyede bir bakılır.
        .task {
            while !Task.isCancelled {
                access.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

/// Ajanın çentik ışığı rengi: renk seçici, varsayılana dön, dene. Renk değiştikçe çentik önizleme olarak yanar.
private struct GlowColorControls: View {
    let agent: CodingAgent
    private let settings = AppSettings.shared
    @State private var previewTask: Task<Void, Never>?

    private var color: Binding<Color> {
        Binding {
            _ = settings.agentGlowColors // değişince görünüm yenilensin
            return agent.glowColor
        } set: { newValue in
            // Renk seçici açılırken aynı rengi geri yazabiliyor; değişmediyse kaydetme (yoksa "Varsayılan"
            // kendiliğinden çıkıyordu). Marka rengine denk gelirse özel renk silinir.
            guard let hex = newValue.hexString, hex != agent.glowColor.hexString else { return }
            agent.setGlowColor(hex == agent.defaultGlowColor.hexString ? nil : newValue)
            schedulePreview()
        }
    }

    var body: some View {
        // Sağa hizalı: "Varsayılan" çıkınca renk kutusu ve Dene yerinden oynamasın diye solda çıkar.
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            if agent.hasCustomGlowColor {
                Button(loc("Varsayılan")) {
                    agent.setGlowColor(nil)
                    schedulePreview()
                }
            }
            ColorPicker(loc("Işık rengi"), selection: color, supportsOpacity: false)
                .labelsHidden()
                .help(loc("Işık rengi"))
            Button(loc("Dene")) { AgentInbox.shared.previewGlow(for: agent) }
        }
        .font(.caption)
        .controlSize(.small)
    }

    /// Renk seçici sürüklenirken art arda değer gelir; durunca bir kez yanar.
    private func schedulePreview() {
        previewTask?.cancel()
        previewTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            AgentInbox.shared.previewGlow(for: agent)
        }
    }
}

private struct AgentSettingsRow: View {
    let found: FoundAgent
    private let inbox = AgentInbox.shared

    private var appNames: String {
        found.apps.map(\.name).formatted(.list(type: .and).locale(AppLanguage.current.locale))
    }

    var body: some View {
        HStack(spacing: 10) {
            if let icon = found.apps.first?.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 28, height: 28)
            }
            VStack(alignment: .leading, spacing: 1) {
                // Bağlantı durumu adın hemen yanında.
                HStack(spacing: 10) {
                    Text(verbatim: found.agent.name)
                    switch found.agent {
                    case .antigravity, .claudeCode:
                        connectButton
                    case .codex:
                        Text(loc("Yakında"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(loc("\(appNames) uygulamasında"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error = inbox.connectionErrors[found.agent] {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                GlowColorControls(agent: found.agent)
                    .padding(.top, 3)
            }
        }
    }

    private var connectHelp: String {
        found.agent == .claudeCode
            ? loc("Claude Code'un ayar dosyasına (~/.claude/settings.json) NotchPoint'in hook'larını ekler")
            : loc("Antigravity'nin hook ayarına (~/.gemini/config/hooks.json) NotchPoint'i ekler")
    }

    /// Bağla: ajanın ayar dosyasına NotchPoint köprüsünü yazar (AntigravityBridge / ClaudeBridge). Kes: geri siler.
    @ViewBuilder
    private var connectButton: some View {
        if inbox.connected.contains(found.agent) {
            HStack(spacing: 8) {
                Label(loc("Bağlı"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Button(loc("Kes")) { inbox.setConnected(false, agent: found.agent) }
            }
            .font(.caption)
            .controlSize(.small)
        } else {
            Button(loc("Bağla")) { inbox.setConnected(true, agent: found.agent) }
                .controlSize(.small)
                .help(connectHelp)
        }
    }
}
