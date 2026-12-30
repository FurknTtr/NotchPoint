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
                if let server = step.tool?.server {
                    Text(loc("\(server) aracı"))
                        .font(.system(size: 11))
                        .lineLimit(1)
                        .layoutPriority(-1)
                }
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

/// Araca verilen bilgiler: başlık ve açıklama metni önde, gerisi "6 bilgi daha" düğmesinde. Hiçbiri kaybolmaz.
private struct ToolDetails: View {
    let tool: ToolSummary
    @State private var isExpanded = false

    /// Toplam bu kadar bilgi varsa düğmeye gerek yok; öne çıkan yoksa da bu kadarı görünür.
    private static let fewFields = 3

    private var alwaysShown: Int {
        if tool.fields.count <= Self.fewFields { return tool.rest.count }
        return tool.headline == nil && tool.text == nil ? Self.fewFields : 0
    }

    var body: some View {
        let hidden = tool.rest.count - alwaysShown
        VStack(alignment: .leading, spacing: 5) {
            if let headline = tool.headline {
                Text(verbatim: headline)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.95))
                    .textSelection(.enabled)
            }
            if let text = tool.text {
                Text(verbatim: text)
                    .foregroundStyle(.white.opacity(0.75))
                    .textSelection(.enabled)
            }
            list(tool.rest.prefix(alwaysShown))
            if hidden > 0 {
                Button { withAnimation(.snappy) { isExpanded.toggle() } } label: {
                    HStack(spacing: 4) {
                        Text(isExpanded ? loc("Gizle") : loc("\(hidden) bilgi daha"))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                }
                .buttonStyle(RowButtonStyle(isTight: true))
                if isExpanded { list(tool.rest.dropFirst(alwaysShown)) }
            }
        }
        .font(.system(size: 11))
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Solda ad, sağda değer. Uzun değer kesilmez, alt satıra iner.
    private func list(_ fields: ArraySlice<ToolSummary.Field>) -> some View {
        ForEach(fields.indices, id: \.self) { index in
            let field = fields[index]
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
}
