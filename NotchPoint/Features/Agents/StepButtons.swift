//
//  StepButtons.swift
//  NotchPoint
//

import SwiftUI

/// Bekleyen işin düğmeleri; satırda da okuma görünümünde de aynı. Claude'da ve Codex'in hook'unda karar doğrudan ajana
/// yazılır; Gemini'de ve Codex'in penceresindeki izinde ajanın kendi düğmesine basılır (Erişilebilirlik izni gerekir).
/// Çentikten cevaplanamayan iş uygulamasında açılır.
struct StepButtons: View {
    let thread: AgentThread
    let step: AgentStep
    var isTight = false

    @Environment(\.lockedSteps) private var lockedSteps

    private var inbox: AgentInbox { .shared }
    private var trusted: Bool { AccessibilityAccess.shared.isTrusted }

    var body: some View {
        HStack(spacing: 6) {
            if step.isAnswering { ProgressView().controlSize(.small) }
            if step.isPlan {
                Button(loc("Planı aç")) { inbox.open(thread) }
                    .buttonStyle(RowButtonStyle(isTight: isTight))
            } else if step.request != nil {
                decision { inbox.answerHook(thread: thread.id, step: step.id, allow: $0) }
            } else if step.windowPromptReason != nil, trusted {
                decision { inbox.answerCodexPrompt(thread: thread.id, step: step.id, allow: $0) }
            } else if thread.agent == .antigravity, trusted {
                decision { answerGemini($0 ? .once : .deny) }
                // Gemini'nin kalan iki izin seçeneği.
                Menu {
                    Button(loc("Bu sohbette hep izin ver")) { answerGemini(.conversation) }
                    Button(loc("Her zaman izin ver")) { answerGemini(.always) }
                } label: {
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(RowButtonStyle(isTight: isTight))
                .fixedSize()
                .accessibilityLabel(loc("Diğer izin seçenekleri"))
            } else {
                Button(thread.openTitle) { inbox.open(thread) }
                    .buttonStyle(RowButtonStyle(isTight: isTight))
            }
        }
        .disabled(step.isAnswering || lockedSteps.contains(step.id))
    }

    @ViewBuilder
    private func decision(_ answer: @escaping (Bool) -> Void) -> some View {
        Button(loc("Reddet")) { answer(false) }
            .buttonStyle(RowButtonStyle(isTight: isTight))
        Button(loc("İzin ver")) { answer(true) }
            .buttonStyle(RowButtonStyle(tint: thread.agent.glowColor, isTight: isTight))
    }

    private func answerGemini(_ answer: GeminiApprovalPresser.Answer) {
        inbox.answerGemini(thread: thread.id, step: step.id, answer: answer)
    }
}
