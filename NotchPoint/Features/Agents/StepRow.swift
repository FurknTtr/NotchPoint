//
//  StepRow.swift
//  NotchPoint
//

import SwiftUI

/// Okuma görünümünde bekleyen tek iş: başlık ve düğmeler, altında komutun, yolun ya da araca verilen bilgilerin tamamı.
struct StepRow: View {
    let thread: AgentThread
    let step: AgentStep

    /// Çentikten cevaplanamıyorsa nerede cevaplanacağı.
    private var hint: String? {
        if step.isPlan || step.request != nil { return nil }
        let trusted = AccessibilityAccess.shared.isTrusted
        switch thread.agent {
        case .antigravity:
            return trusted ? nil : loc("Onayı Gemini uygulamasında ver ya da buradan vermek için NotchPoint'e izin ver.")
        case .codex:
            return step.windowPromptReason != nil && trusted ? nil : loc("Cevabını Codex'te ver.")
        case .claudeCode:
            return loc("Cevabını Claude'da ver.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text([step.agentName, step.tool?.name ?? step.title].compactMap(\.self).joined(separator: " · "))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(step.tool == nil ? 1 : nil)
                Spacer(minLength: 8)
                // Codex çentik cevap verene kadar kendi sorusunu göstermiyor; orada cevaplamak isteyen için.
                if thread.agent == .codex, step.request != nil {
                    Button(loc("Codex'te cevapla")) {
                        AgentInbox.shared.leaveToCodex(thread: thread.id, step: step.id)
                        AgentInbox.shared.open(thread)
                    }
                    .buttonStyle(RowButtonStyle())
                }
                StepButtons(thread: thread, step: step)
            }
            if let tool = step.tool {
                ToolDetails(tool: tool)
            } else if !step.isPlan {
                Text(verbatim: step.target)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let problem = step.problem {
                Text(problem).foregroundStyle(.orange)
            }
            if let hint {
                HStack(spacing: 6) {
                    Text(hint)
                    if thread.agent == .antigravity {
                        Button(loc("İzin ver")) { AccessibilityAccess.shared.request() }
                            .controlSize(.small)
                    }
                }
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(.white.opacity(0.5))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.4)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(thread.agent.glowColor))
    }
}

/// Aracın sunucusu ve ona verilen bütün bilgiler: solda ad, sağda değer. Uzun değer kesilmez, alt satıra iner.
private struct ToolDetails: View {
    let tool: ToolSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let server = tool.server {
                Text(loc("\(server) aracı"))
                    .foregroundStyle(.white.opacity(0.45))
            }
            ForEach(tool.fields.indices, id: \.self) { index in
                let field = tool.fields[index]
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: field.name)
                        .foregroundStyle(.white.opacity(field.isInternal ? 0.35 : 0.5))
                        .frame(width: 120, alignment: .leading)
                    Text(verbatim: field.value)
                        .foregroundStyle(.white.opacity(field.isInternal ? 0.35 : 0.9))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .font(.system(size: 11))
        .fixedSize(horizontal: false, vertical: true)
    }
}
