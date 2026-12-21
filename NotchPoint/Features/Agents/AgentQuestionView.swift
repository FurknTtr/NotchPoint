//
//  AgentQuestionView.swift
//  NotchPoint
//

import SwiftUI

/// Ajanın seçenekli sorusu: Claude `AskUserQuestion`, Gemini `ask_question`.
struct AgentQuestion {
    struct Option {
        let label: String
        let detail: String?
    }

    let text: String
    let options: [Option]
    let allowsMultiple: Bool

    init?(claude raw: [String: Any]) {
        guard let text = raw["question"] as? String else { return nil }
        self.text = text
        options = (raw["options"] as? [[String: Any]] ?? []).compactMap { option in
            (option["label"] as? String).map { Option(label: $0, detail: option["description"] as? String) }
        }
        allowsMultiple = raw["multiSelect"] as? Bool ?? false
    }

    init?(gemini raw: [String: Any]) {
        guard let text = raw["question"] as? String else { return nil }
        self.text = text
        options = (raw["options"] as? [String] ?? []).map { Option(label: $0, detail: nil) }
        allowsMultiple = raw["is_multi_select"] as? Bool ?? false
    }
}

/// Sorunun kartı, Claude uygulamasındaki soru kutusu gibi: harfli satırlar (çoklu seçimde onay kutusu), son satır
/// yazılabilen "Başka bir şey". Birden çok soru sayfalanır (‹ 1/2 ›). Alttaki yanıt çubuğuyla karışmasın diye
/// bilerek ona benzemez. Tek soruda satıra basmak cevabı gönderir.
struct AgentQuestionView: View {
    let threadID: AgentThread.ID
    let step: AgentStep
    let agent: CodingAgent
    /// Kapalıysa (Gemini'de Erişilebilirlik izni yok) soru sadece gösterilir.
    let canAnswer: Bool

    private var inbox: AgentInbox { .shared }
    private var page: Int { step.page }
    private var question: AgentQuestion { step.questions[page] }
    private var isLastPage: Bool { page == step.questions.count - 1 }
    private var sendsOnTap: Bool { step.questions.count == 1 && !question.allowsMultiple }
    private var isComplete: Bool { step.questions.indices.allSatisfy { !step.answer(to: $0).isEmpty } }

    private var typed: Binding<String> {
        Binding(get: { step.typed[page] ?? "" }, set: {
            inbox.typeAnswer(thread: threadID, step: step.id, question: page, text: $0)
        })
    }

    private func show(_ page: Int) {
        inbox.showQuestion(thread: threadID, step: step.id, page: page)
    }

    /// Sıradaki soru; son sayfada hepsi cevaplıysa gönderir, değilse cevapsız kalan ilk soruya döner.
    private func advance() {
        if !isLastPage {
            show(page + 1)
        } else if isComplete {
            inbox.sendAnswers(thread: threadID, step: step.id)
        } else if let missing = step.questions.indices.first(where: { step.answer(to: $0).isEmpty }) {
            show(missing)
        }
    }

    private func pick(_ option: Int) {
        inbox.pickOption(thread: threadID, step: step.id, question: page, option: option)
        if sendsOnTap {
            inbox.sendAnswers(thread: threadID, step: step.id)
        } else if !question.allowsMultiple, !isLastPage {
            show(page + 1)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: question.text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.95))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)
                .padding(.bottom, 4)
            ForEach(question.options.indices, id: \.self) { option in
                OptionRow(mark: mark(option), tint: agent.glowColor, option: question.options[option],
                          isPicked: step.picks[page]?.contains(option) ?? false) { pick(option) }
                    .disabled(!canAnswer)
            }
            if canAnswer {
                OwnAnswerRow(mark: mark(question.options.count), tint: agent.glowColor, text: typed,
                             showsSend: sendsOnTap, onSend: advance)
                    // Sayfa değişince yazı alanı yenilensin (geri alma geçmişi ve yükseklik öbür soruya taşınmasın).
                    .id(page)
            }
            if !sendsOnTap { footer }
            if let problem = step.problem {
                Text(problem)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 6)
            } else if !canAnswer {
                HStack(spacing: 6) {
                    Text(loc("Cevabını Gemini'de ver ya da buradan cevaplamak için NotchPoint'e izin ver."))
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                    Button(loc("İzin ver")) { AccessibilityAccess.shared.request() }
                        .controlSize(.small)
                }
                .padding(.horizontal, 6)
            }
        }
        .disabled(step.isAnswering)
        .opacity(step.isAnswering ? 0.6 : 1)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.12)))
    }

    private var footer: some View {
        HStack(spacing: 4) {
            if step.questions.count > 1 {
                pageButton("chevron.left", help: loc("Önceki soru"), to: page - 1)
                Text(verbatim: "\(page + 1)/\(step.questions.count)")
                    .monospacedDigit()
                pageButton("chevron.right", help: loc("Sonraki soru"), to: page + 1)
            }
            if question.allowsMultiple {
                Text(loc("\(pickedCount) seçili"))
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.leading, 6)
            }
            Spacer(minLength: 8)
            if canAnswer {
                Button(isLastPage ? loc("Gönder") : loc("İleri"), action: advance)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(step.answer(to: page).isEmpty)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.white.opacity(0.65))
        .padding(.horizontal, 4)
        .padding(.top, 6)
    }

    private var pickedCount: Int {
        let own = (step.typed[page] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return (step.picks[page]?.count ?? 0) + (own.isEmpty ? 0 : 1)
    }

    private func pageButton(_ symbol: String, help: String, to target: Int) -> some View {
        let isEnabled = step.questions.indices.contains(target)
        return Button { show(target) } label: {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(isEnabled ? 0.1 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .help(help)
    }

    private func mark(_ index: Int) -> RowMark.Kind {
        question.allowsMultiple ? .checkbox : .letter(String(UnicodeScalar(UInt8(65 + min(index, 25)))))
    }
}

/// Satır başındaki işaret: harf kutusu ya da (çoklu seçimde) onay kutusu; işaretlenince ajanın rengiyle dolar.
private struct RowMark: View {
    enum Kind {
        case letter(String)
        case checkbox
    }

    let kind: Kind
    let tint: Color
    let isPicked: Bool

    private var fill: Color { isPicked ? tint : .white.opacity(0.1) }

    var body: some View {
        switch kind {
        case .letter(let letter):
            Text(verbatim: letter)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isPicked ? tint.readableForeground : .white.opacity(0.6))
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(fill))
        case .checkbox:
            RoundedRectangle(cornerRadius: 4)
                .fill(isPicked ? fill : .clear)
                .strokeBorder(.white.opacity(isPicked ? 0 : 0.35), lineWidth: 1)
                .frame(width: 16, height: 16)
                .overlay {
                    if isPicked {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(tint.readableForeground)
                    }
                }
                .frame(width: 22, height: 22)
        }
    }
}

private struct OptionRow: View {
    let mark: RowMark.Kind
    let tint: Color
    let option: AgentQuestion.Option
    let isPicked: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 9) {
                RowMark(kind: mark, tint: tint, isPicked: isPicked)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: option.label)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.95))
                    if let detail = option.detail, !detail.isEmpty {
                        Text(verbatim: detail)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 22)
                Spacer(minLength: 0)
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(isHovered ? 0.1 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// Son satır: kendi cevabın. Diğer satırlarla aynı düzen, ⏎ gönderir.
private struct OwnAnswerRow: View {
    let mark: RowMark.Kind
    let tint: Color
    @Binding var text: String
    let showsSend: Bool
    let onSend: () -> Void
    @State private var isHovered = false
    @State private var textHeight: CGFloat = 15

    private var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            RowMark(kind: mark, tint: tint, isPicked: hasText)
            ReplyTextView(text: $text, height: $textHeight, focusOnAppear: false) {
                if hasText { onSend() }
            }
            .frame(height: textHeight)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(loc("Başka bir şey"))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.4))
                        .allowsHitTesting(false)
                }
            }
            .padding(.top, 3)
            if showsSend, hasText {
                Button(action: onSend) {
                    Image(systemName: "return")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.15)))
                }
                .buttonStyle(.plain)
                .help(loc("Gönder"))
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(isHovered || hasText ? 0.1 : 0)))
        .onHover { isHovered = $0 }
    }
}
