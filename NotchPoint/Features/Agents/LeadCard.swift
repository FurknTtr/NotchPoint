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
    /// Yanıtın sorunu yanıt yerinde yazar; sola geçen worker'da o yer yok.
    private var problem: String? {
        thread.steps.first?.problem ?? thread.stopProblem ?? (inbox.lead(of: thread) == nil ? nil : thread.replyProblem)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if AgentLinks.shared.isNew(thread.linkKey) {
                // Etiket adı daraltmasın: yanına sığmıyorsa alttaki mesajın başına iner.
                ViewThatFits(in: .horizontal) {
                    top(tag: .besideName)
                    top(tag: .below)
                }
            } else {
                top(tag: nil)
            }
            if board.openMenu == thread.id {
                WrappingRow { ThreadMenuButtons(thread: thread) }
                Spacer(minLength: 0)
            } else {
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

    private enum TagPlace { case besideName, below }

    /// Ad ve altındaki son mesaj.
    private func top(tag: TagPlace?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            header(showsTag: tag == .besideName)
            if board.openMenu != thread.id, tag == .below || thread.userMessage != nil {
                HStack(spacing: 5) {
                    if tag == .below { NewTag() }
                    if let message = thread.userMessage {
                        RowText(thread.messageSender.map { "\($0): \(message)" } ?? loc("Sen: \(message)"), isStrong: false)
                            .opacity(0.7)
                    }
                }
                // Etiketin adın yanına sığıp sığmadığına mesajın uzunluğu karışmasın.
                .frame(idealWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func header(showsTag: Bool) -> some View {
        HStack(spacing: 4) {
            if thread.isPinned { PinMark() }
            Button { board.open(thread.id) } label: {
                MarqueeText(thread.displayName, font: .system(size: 13, weight: .semibold))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showsTag { NewTag() }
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
                MoreStepsMark(thread: thread)
                Spacer(minLength: 0)
                if step.questions.isEmpty { StepButtons(thread: thread, step: step) } else { answers(to: step) }
            }
        } else if let question = thread.closingQuestion, thread.canAnswerClosing, !isWriting {
            closingAnswers(question)
        } else if thread.canReply {
            ReplyComposer(thread: thread, focusOnAppear: isWriting)
        }
    }

    /// Satırdaki kuralın aynısı: kısa ve sığan seçenekler burada, değilse bütün panelde.
    private func answers(to step: AgentStep) -> some View {
        ViewThatFits(in: .horizontal) {
            if let options = thread.shortOptions(of: step) {
                HStack(spacing: 6) {
                    ForEach(options.indices, id: \.self) { index in
                        Button(options[index].label) { inbox.answer(thread: thread.id, step: step.id, option: index) }
                            .buttonStyle(RowButtonStyle(tint: index == 0 ? thread.agent.glowColor : nil))
                            .quickHint(options[index].detail ?? "", isEnabled: !(options[index].detail ?? "").isEmpty,
                                       alignment: .leading, maxWidth: 240)
                    }
                }
            }
            Button(loc("Cevapla")) { board.open(thread.id) }
                .buttonStyle(RowButtonStyle(tint: thread.agent.glowColor))
        }
        .disabled(step.isAnswering || lockedSteps.contains(step.id))
    }

    /// Cevap sohbete mesaj olarak gider; kalem yazı yerini açar, sola geçen worker'a yazılmadığı için onda yok.
    private func closingAnswers(_ question: ClosingQuestion) -> some View {
        WrappingRow {
            ForEach(question.choices.prefix(3).indices, id: \.self) { index in
                Button(question.choices[index]) { inbox.send(question.choices[index], to: thread) }
                    .buttonStyle(RowButtonStyle(tint: index == 0 ? thread.agent.glowColor : nil))
            }
            if thread.canReply {
                Button { isWriting = true } label: { Image(systemName: "pencil") }
                    .buttonStyle(RowButtonStyle())
                    .accessibilityLabel(loc("Yanıt yaz"))
            }
        }
        .disabled(thread.isSending || lockedSteps.contains(question.id))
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
