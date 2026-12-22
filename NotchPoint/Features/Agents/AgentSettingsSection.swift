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
            let connected = detector.found.map(\.agent).filter { inbox.connected.contains($0) }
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
        inbox.refreshConnection()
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

/// Codex yeni hook'ları kullanıcı kendisinde onaylayana kadar çalıştırmıyor; ilk olay gelene kadar hatırlatılır.
private struct CodexTrustHint: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(loc("Son bir adım: Codex yeni hook'ları senden onay almadan çalıştırmaz. ChatGPT ayarlarında soldaki Kodlama › Hook'lar sayfasını açıp NotchPoint'in hook'larını onayla."))
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            Button(loc("ChatGPT ayarlarını aç")) {
                // Uygulama doğrudan Hook'lar sayfasını açan bir adres tanımıyor (izinli bölümler listesinde yok).
                if let url = URL(string: "codex://settings") { NSWorkspace.shared.open(url) }
            }
            .font(.caption)
            .controlSize(.small)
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
                    connectButton
                }
                Text(loc("\(appNames) uygulamasında"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error = inbox.connectionErrors[found.agent] {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if found.agent == .codex, inbox.connected.contains(.codex), !AppSettings.shared.codexHooksConfirmed {
                    CodexTrustHint()
                        .padding(.top, 3)
                }
                GlowColorControls(agent: found.agent)
                    .padding(.top, 3)
            }
        }
    }

    private var connectHelp: String {
        switch found.agent {
        case .claudeCode: loc("Claude Code'un ayar dosyasına (~/.claude/settings.json) NotchPoint'in hook'larını ekler")
        case .antigravity: loc("Antigravity'nin hook ayarına (~/.gemini/config/hooks.json) NotchPoint'i ekler")
        case .codex: loc("Codex'in hook ayarına (~/.codex/hooks.json) NotchPoint'i ekler")
        }
    }

    /// Bağla: ajanın ayar dosyasına NotchPoint köprüsünü yazar (AntigravityBridge / ClaudeBridge / CodexBridge). Kes: geri siler.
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
