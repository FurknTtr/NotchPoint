//
//  AgentConnections.swift
//  NotchPoint
//

import Foundation

/// Ajanların hook bağlantısı: hangisi bağlı, bağlama ve kesme. Her ajanın kaydını ve betiğini kendi köprüsü yazar
/// (`ClaudeBridge`, `CodexBridge`, `AntigravityBridge`); köprüler sadece buradan çağrılır.
@Observable
final class AgentConnections {
    static let shared = AgentConnections()

    private(set) var connected: Set<CodingAgent> = []
    private(set) var errors: [CodingAgent: String] = [:]

    private init() {}

    /// Açılışta: kurulu köprüler tazelenir (NotchPoint'in yeri ya da betik değişmiş olabilir).
    func start() {
        AntigravityBridge.refreshIfInstalled()
        ClaudeBridge.refreshScriptIfInstalled()
        CodexBridge.refreshIfInstalled()
        refresh()
    }

    func refresh() {
        connected = []
        if AntigravityBridge.isInstalled { connected.insert(.antigravity) }
        if ClaudeBridge.isInstalled { connected.insert(.claudeCode) }
        if CodexBridge.isInstalled {
            connected.insert(.codex)
            // Ayarlar'a dönünce uyarı hemen kalksın, ilk olay beklenmesin.
            if !AppSettings.shared.codexHooksConfirmed, CodexBridge.isApproved {
                AppSettings.shared.codexHooksConfirmed = true
            }
        }
    }

    func setConnected(_ connected: Bool, agent: CodingAgent) {
        do {
            switch agent {
            case .antigravity: try connected ? AntigravityBridge.install() : AntigravityBridge.uninstall()
            case .claudeCode: try connected ? ClaudeBridge.install() : ClaudeBridge.uninstall()
            case .codex:
                try connected ? CodexBridge.install() : CodexBridge.uninstall()
                AppSettings.shared.codexHooksConfirmed = false
            }
            errors[agent] = nil
        } catch {
            errors[agent] = error.localizedDescription
        }
        refresh()
    }
}
