//
//  HookRouter.swift
//  NotchPoint
//

import Foundation

/// Betikten gelen isteği hangi ajandan geldiyse onun işleyicisine yollar. Yolun başı ajanı söyler
/// (`/claude/Stop`); yolu her ajanın kendi köprü betiği yazar.
enum HookRouter {
    static func route(_ request: AgentSocketRequest, to inbox: AgentInbox) {
        if request.path.hasPrefix("/claude/") {
            inbox.handleClaude(request)
        } else if request.path.hasPrefix("/codex/") {
            inbox.handleCodex(request)
        } else {
            inbox.handleGemini(request)
        }
    }
}
