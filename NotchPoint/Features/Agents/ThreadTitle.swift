//
//  ThreadTitle.swift
//  NotchPoint
//

import Foundation

/// Sohbetin kendi uygulamasındaki adı. Hook söylemiyor, her ajanın kendi kaydından okunur.
nonisolated enum ThreadTitle {
    @concurrent
    static func find(agent: CodingAgent, id: String, transcript: String?) async -> String? {
        let title: String? = switch agent {
        case .claudeCode: if let transcript { await ClaudeTranscript.title(path: transcript) } else { nil }
        case .codex: CodexTranscript.titles()[id]
        case .antigravity: GeminiConversations.title(of: id)
        }
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}
