//
//  StepRow.swift
//  NotchPoint
//

import SwiftUI

/// Onay bekleyen tek iş: başlık, komut/yol (tıklayınca tamamı), İzin ver / Reddet. Claude'da karar doğrudan
/// hook'a yazılır (izin gerekmez); Gemini'de kendi sorusuna basılır (Erişilebilirlik izni gerekir).
struct StepRow: View {
    let thread: AgentThread
    let step: AgentStep
    let trusted: Bool
    @State private var isExpanded = false

    private func answer(_ answer: GeminiApprovalPresser.Answer) {
        AgentInbox.shared.answerGemini(thread: thread.id, step: step.id, answer: answer)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(step.title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.orange.opacity(0.9))
            if !step.isPlan {
                Text(verbatim: step.target)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(isExpanded ? nil : 2)
                    .truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: isExpanded)
                    .contentShape(Rectangle())
                    .onTapGesture { isExpanded.toggle() }
                    .help(isExpanded ? loc("Kısalt") : loc("Tamamını göster"))
            }
            if thread.agent != .antigravity {
                if step.isPlan {
                    Button(loc("Planı aç"), systemImage: "arrow.up.forward.app") { AgentInbox.shared.open(thread) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                } else if step.request != nil {
                    hookButtons
                } else if step.windowPromptReason != nil, trusted {
                    promptButtons
                } else {
                    Text(thread.agent == .codex ? loc("Cevabını Codex'te ver.") : loc("Cevabını Claude'da ver."))
                }
            } else if trusted {
                buttons
            } else {
                Text(loc("Onayı Gemini uygulamasında ver ya da buradan vermek için NotchPoint'e izin ver."))
                Button(loc("İzin ver")) { AccessibilityAccess.shared.request() }
                    .controlSize(.small)
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(.white.opacity(0.5))
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(.orange.opacity(0.08)))
    }

    private var hookButtons: some View {
        HStack {
            // Codex çentik cevap verene kadar kendi sorusunu göstermiyor; orada cevaplamak isteyen için.
            if thread.agent == .codex {
                Button(loc("Codex'te cevapla")) {
                    AgentInbox.shared.leaveToCodex(thread: thread.id, step: step.id)
                    AgentInbox.shared.open(thread)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.6))
            }
            Spacer(minLength: 8)
            Button(loc("Reddet")) { AgentInbox.shared.answerHook(thread: thread.id, step: step.id, allow: false) }
                .buttonStyle(.bordered)
            Button(loc("İzin ver")) { AgentInbox.shared.answerHook(thread: thread.id, step: step.id, allow: true) }
                .buttonStyle(.borderedProminent)
        }
        .controlSize(.small)
    }

    /// Codex'in kendi penceresindeki izin sorusu.
    private var promptButtons: some View {
        HStack {
            if let problem = step.problem {
                Text(problem)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            if step.isAnswering {
                ProgressView().controlSize(.small)
            }
            Button(loc("Reddet")) { AgentInbox.shared.answerCodexPrompt(thread: thread.id, step: step.id, allow: false) }
                .buttonStyle(.bordered)
            Button(loc("İzin ver")) { AgentInbox.shared.answerCodexPrompt(thread: thread.id, step: step.id, allow: true) }
                .buttonStyle(.borderedProminent)
        }
        .controlSize(.small)
        .disabled(step.isAnswering)
    }

    private var buttons: some View {
        HStack {
            if let problem = step.problem {
                Text(problem)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            if step.isAnswering {
                ProgressView().controlSize(.small)
            }
            Button(loc("Reddet")) { answer(.deny) }
                .buttonStyle(.bordered)
            // Gemini'nin üç izin seçeneği: düğme "bu sefer", menü kalan ikisi.
            Menu {
                Button(loc("Bu sohbette hep izin ver")) { answer(.conversation) }
                Button(loc("Her zaman izin ver")) { answer(.always) }
            } label: {
                Text(loc("İzin ver"))
            } primaryAction: {
                answer(.once)
            }
            .menuStyle(.button)
            .buttonStyle(.borderedProminent)
            .fixedSize()
        }
        .controlSize(.small)
        .disabled(step.isAnswering)
    }
}
