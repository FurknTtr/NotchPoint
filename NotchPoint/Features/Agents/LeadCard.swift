//
//  LeadCard.swift
//  NotchPoint
//

import SwiftUI

/// Ekibin solundaki üst ajan: son mesaj, kısa özet ve yanıt yeri. İzin, soru ya da tur sonu sorusu varsa özetin yerini alır.
/// Boyu sabit; basınca sohbet okunur.
struct LeadCard: View {
    let thread: AgentThread

    @Environment(CardBoard.self) private var board
    @Environment(\.lockedSteps) private var lockedSteps
    @State private var isHovered = false
    /// Tur sonu sorusuna düğmeyle değil yazarak cevap (kalem).
    @State private var isWriting = false

    private var inbox: AgentInbox { .shared }
    private var problem: String? { thread.steps.first?.problem ?? thread.stopProblem }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            header
            if board.openMenu == thread.id {
                WrappingRow { ThreadMenuButtons(thread: thread) }
                Spacer(minLength: 0)
            } else {
                if let message = thread.userMessage {
                    RowText(thread.messageSender.map { "\($0): \(message)" } ?? loc("Sen: \(message)"), isStrong: false)
                        .opacity(0.7)
                }
                content
                if let problem {
                    Text(problem)
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                        .allowsHitTesting(false)
                }
                Spacer(minLength: 0)
                bottom
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            Button { board.open(thread.id) } label: { Color.clear }
                .buttonStyle(RowBackgroundStyle(border: thread.isWaiting ? thread.agent.glowColor : nil, isHovered: isHovered))
                .accessibilityLabel(thread.displayName)
        }
        .onHover { isHovered = $0 }
        .onChange(of: thread.closingQuestion == nil) { isWriting = false }
    }

    private var header: some View {
        HStack(spacing: 4) {
            if thread.isPinned { PinMark() }
            if board.naming == thread.id {
                ThreadNameField(thread: thread) { board.naming = nil }
            } else {
                Button { board.open(thread.id) } label: {
                    MarqueeText(thread.displayName, font: .system(size: 13, weight: .semibold))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if board.openMenu == thread.id {
                Spacer(minLength: 0)
                RowGlyphButton(symbol: "xmark", title: loc("Kapat"), size: 10) {
                    withAnimation(.snappy) { board.openMenu = nil }
                }
            } else {
                MenuGlyph(thread: thread)
            }
        }
        .frame(height: 20)
    }

    @ViewBuilder
    private var content: some View {
        if let step = thread.steps.first {
            if let tool = step.tool {
                ToolSummaryView(tool: tool, agentName: step.agentName)
            } else if step.questions.isEmpty {
                RowStepText(step: step, lines: 3)
                    .allowsHitTesting(false)
            } else {
                paragraph(step.questions[0].text, isStrong: true)
            }
        } else if thread.phase == .working {
            paragraph(thread.statusText, isStrong: false)
        } else if let question = thread.closingQuestion {
            paragraph(question.text, isStrong: true)
        } else {
            paragraph(thread.summary ?? thread.statusText, isStrong: false)
        }
    }

    private func paragraph(_ text: String, isStrong: Bool) -> some View {
        Text(verbatim: text)
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(isStrong ? 0.95 : 0.75))
            .frame(maxWidth: .infinity, alignment: .leading)
            // Yer kalmazsa yazı kısalır, düğmeler ve yanıt yeri değil.
            .layoutPriority(-1)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var bottom: some View {
        if let step = thread.steps.first {
            HStack(spacing: 6) {
                if thread.steps.count > 1 {
                    Text(verbatim: "+\(thread.steps.count - 1)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                        .allowsHitTesting(false)
                }
                Spacer(minLength: 0)
                if step.questions.isEmpty { StepButtons(thread: thread, step: step) } else { answers(to: step) }
            }
        } else if thread.canReply {
            if let question = thread.closingQuestion, !isWriting {
                closingAnswers(question)
            } else {
                ReplyComposer(thread: thread, focusOnAppear: isWriting)
            }
        }
    }

    /// Satırdaki kuralın aynısı: kısa ve sığan seçenekler burada, değilse bütün panelde.
    private func answers(to step: AgentStep) -> some View {
        let question = step.questions[0]
        let canAnswer = thread.agent == .claudeCode || AccessibilityAccess.shared.isTrusted
        let isShort = canAnswer && step.questions.count == 1 && !question.allowsMultiple && question.options.count <= 3
        return ViewThatFits(in: .horizontal) {
            if isShort {
                HStack(spacing: 6) {
                    ForEach(question.options.indices, id: \.self) { index in
                        Button(question.options[index].label) {
                            inbox.pickOption(thread: thread.id, step: step.id, question: 0, option: index)
                            inbox.sendAnswers(thread: thread.id, step: step.id)
                        }
                        .buttonStyle(RowButtonStyle(tint: index == 0 ? thread.agent.glowColor : nil))
                        .quickHint(question.options[index].detail ?? "", isEnabled: !(question.options[index].detail ?? "").isEmpty,
                                   alignment: .leading, maxWidth: 240)
                    }
                }
            }
            Button(loc("Cevapla")) { board.open(thread.id) }
                .buttonStyle(RowButtonStyle(tint: thread.agent.glowColor))
        }
        .disabled(step.isAnswering || lockedSteps.contains(step.id))
    }

    /// Cevap sohbete mesaj olarak gider; kalem yazı yerini açar.
    private func closingAnswers(_ question: ClosingQuestion) -> some View {
        WrappingRow {
            ForEach(question.choices.prefix(3).indices, id: \.self) { index in
                Button(question.choices[index]) { inbox.send(question.choices[index], to: thread) }
                    .buttonStyle(RowButtonStyle(tint: index == 0 ? thread.agent.glowColor : nil))
            }
            Button { isWriting = true } label: { Image(systemName: "pencil") }
                .buttonStyle(RowButtonStyle())
                .accessibilityLabel(loc("Yanıt yaz"))
        }
        .disabled(thread.isSending)
    }
}

/// Araç izni: ne istendiği, aracın adı ve isteği anlatan değer.
private struct ToolSummaryView: View {
    let tool: ToolSummary
    let agentName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text([agentName, loc("Araç kullanmak istiyor")].compactMap(\.self).joined(separator: " · "))
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: tool.name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.95))
                if let value = tool.value {
                    Text(verbatim: value)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7).fill(.black.opacity(0.6)))
        }
        .lineLimit(1)
        .allowsHitTesting(false)
    }
}
