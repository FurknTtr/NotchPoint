//
//  ThreadRow.swift
//  NotchPoint
//

import SwiftUI

/// Bir sohbetin ince satırı: ad, ajan, kısa özet, durum. Bekleyen izin ve kısa soru satırda tek tıkla cevaplanır; satırın
/// kalan yerine basınca sohbet okunur (`ThreadReader`). ⋯ satırı yazılı düğmelere çevirir.
struct ThreadRow: View {
    enum Place {
        /// Kimseye bağlı değil: bütün genişlik.
        case solo
        /// Ekibin sağında: dar ve boyu sabit.
        case member
    }

    let thread: AgentThread
    var place = Place.solo
    /// Bağlı satırda komutun yanında etikete de yer var (büyük panel).
    var isWide = false
    /// Üstteki ve alttaki boşluk.
    var padding: CGFloat = 6
    /// Başka bir worker'ın altında, girintili; amblemi yok.
    var isNested = false
    /// Adın altında ajanın adı yerine kimin açtığı yazar.
    var showsOpener = false

    @Environment(CardBoard.self) private var board
    @Environment(\.lockedSteps) private var lockedSteps
    @State private var isHovered = false

    private var inbox: AgentInbox { .shared }
    /// Dar satırda izin isterken yer komuta ve düğmelere kalır; amblemin çerçevesi yeter.
    private var showsNewTag: Bool {
        place == .member && (isWide || !thread.isWaiting) && AgentLinks.shared.isNew(thread.linkKey)
    }
    private var showsMenu: Bool { board.openMenu == thread.id }
    private var problem: String? { thread.steps.first?.problem ?? thread.stopProblem ?? thread.replyProblem }
    private var onOpen: () -> Void { { board.open(thread.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if showsMenu { ThreadMenu(thread: thread, isTight: place == .member) } else { content }
            }
            .frame(height: 26)
            if place == .solo { PinLimitAsk(threads: [thread]) }
            if let problem, place != .member {
                Text(problem)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            Button(action: onOpen) { Color.clear }
                .buttonStyle(RowBackgroundStyle(border: thread.isWaiting ? thread.agent.glowColor : nil, isHovered: isHovered || board.highlighted == thread.id))
                .accessibilityLabel(thread.displayName)
        }
        .onHover {
            isHovered = $0
            if place == .member, !isNested { board.highlight(thread.id, $0) }
        }
    }

    // MARK: - İçerik

    @ViewBuilder
    private var content: some View {
        if place != .member {
            Circle()
                .fill(thread.agent.glowColor)
                .frame(width: 8, height: 8)
                .allowsHitTesting(false)
        }
        if thread.isPinned { PinMark() }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                // İmleçle kaydığı için basışı zemine geçmiyor, kendi düğmesi var.
                Button(action: onOpen) {
                    CappedWidth(width: place == .member && thread.isWaiting ? 72 : 130) {
                        MarqueeText(thread.displayName, font: .system(size: 12, weight: .semibold))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if showsNewTag { NewTag() }
            }
            if place == .member { subtitle }
        }
        // Ortadaki boş yer adı daraltmasın.
        .layoutPriority(1)
        MenuGlyph(thread: thread)
            .padding(.horizontal, -4)
        if place == .solo { agentName(size: 11) }
        if let step = thread.steps.first {
            if step.questions.isEmpty {
                RowStepText(step: step, problem: place == .member ? step.problem : nil)
                    .allowsHitTesting(false)
                moreCount
                StepButtons(thread: thread, step: step, isTight: place == .member)
            } else {
                question(step)
            }
        } else if thread.phase != .working, let question = thread.closingQuestion {
            closing(question)
        } else {
            middle
            status
        }
    }

    /// Kimin açtığı (açanın kartı yoksa ajanın adı); eksiz yazılır, Türkçe ek her ada uymuyor.
    @ViewBuilder
    private var subtitle: some View {
        if showsOpener, let opener = inbox.opener(of: thread) {
            CappedWidth(width: thread.isWaiting ? (isWide ? 110 : 72) : 150) {
                Text(loc("Açan: \(opener.displayName)"))
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
            }
            .allowsHitTesting(false)
        } else {
            agentName(size: 10)
        }
    }

    /// Bağlı satırda özet yok, yer dar; boyu sabit olduğu için sorun da burada yazar.
    @ViewBuilder
    private var middle: some View {
        if place == .member {
            RowText(problem ?? "", isStrong: false).foregroundStyle(.orange)
        } else {
            RowText(thread.summary ?? "", isStrong: false)
        }
    }

    /// Ajanın adı zaten sohbetin adı yerine yazıyorsa tekrarlanmaz.
    @ViewBuilder
    private func agentName(size: CGFloat) -> some View {
        if thread.displayName != thread.agent.name {
            Text(verbatim: thread.agent.name)
                .font(.system(size: size))
                .foregroundStyle(.white.opacity(0.45))
                .fixedSize()
                .allowsHitTesting(false)
        }
    }

    /// Aynı sohbette sırada bekleyen diğer işler.
    @ViewBuilder
    private var moreCount: some View {
        if thread.steps.count > 1 {
            Text(verbatim: "+\(thread.steps.count - 1)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .fixedSize()
                .allowsHitTesting(false)
        }
    }

    private var status: some View {
        HStack(spacing: 6) {
            if thread.isSending { ProgressView().controlSize(.mini) }
            Text(thread.statusText)
        }
        .font(.system(size: 11))
        .foregroundStyle(.white.opacity(0.5))
        .fixedSize()
        .allowsHitTesting(false)
    }

    // MARK: - Sorular

    /// Tek soru, tek seçim, en çok üç seçenek ve satıra sığıyorsa düğmeleri burada (açıklaması ipucunda); değilse bütün
    /// panelde.
    @ViewBuilder
    private func question(_ step: AgentStep) -> some View {
        let question = step.questions[0]
        let canAnswer = thread.agent == .claudeCode || AccessibilityAccess.shared.isTrusted
        let isShort = canAnswer && step.questions.count == 1 && !question.allowsMultiple && question.options.count <= 3
        moreCount
        ChoiceStrip(text: question.text, choices: isShort ? question.options : [], tint: thread.agent.glowColor,
                    isBusy: step.isAnswering, isLocked: lockedSteps.contains(step.id), onOpen: onOpen) { index in
            inbox.pickOption(thread: thread.id, step: step.id, question: 0, option: index)
            inbox.sendAnswers(thread: thread.id, step: step.id)
        }
    }

    /// Tur bittikten sonraki soru; cevabı sohbete mesaj olarak gider.
    @ViewBuilder
    private func closing(_ question: ClosingQuestion) -> some View {
        if thread.canReply {
            ChoiceStrip(text: question.text, choices: question.choices.map { .init(label: $0, detail: nil) }, tint: thread.agent.glowColor,
                        isBusy: thread.isSending, onOpen: onOpen) { inbox.send(question.choices[$0], to: thread) }
        } else {
            RowText(question.text, isStrong: true)
            status
        }
    }
}
