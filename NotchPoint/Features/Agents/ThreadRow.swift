//
//  ThreadRow.swift
//  NotchPoint
//

import SwiftUI

/// Bir sohbetin ince satırı: ad, kısa özet, durum. Bekleyen izin ve kısa soru satırda tek tıkla cevaplanır; satırın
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
    /// Adın altında kimin açtığı yazar.
    var showsOpener = false

    @Environment(CardBoard.self) private var board
    @Environment(\.lockedSteps) private var lockedSteps
    @State private var isHovered = false
    /// Listenin alt kenarında ipucuna yer yok, adın üstünde çıkar.
    @State private var hintIsAbove = false

    private var inbox: AgentInbox { .shared }
    /// Dar bağlı satırda izin isterken yer komuta ve düğmelere kalır; amblemin çerçevesi yeter.
    private var showsNewTag: Bool {
        (place == .solo || isWide || !thread.isWaiting) && AgentLinks.shared.isNew(thread.linkKey)
    }
    /// Bağlı satırda düğmelere yer kalsın diye ad kısalır.
    private var hasTightName: Bool {
        place == .member && (thread.isWaiting || (thread.shownClosingQuestion != nil && thread.canAnswerClosing))
    }
    /// Seçenekler varken etiket adın altına iner; yanda dursa sığmayıp "Cevapla"ya dönebilirlerdi.
    private var tagIsBelow: Bool {
        if let step = thread.steps.first { return place == .solo && !step.questions.isEmpty }
        return thread.shownClosingQuestion != nil && (place == .solo || thread.canAnswerClosing)
    }
    /// Adı bulunamayan sohbette ajanın adı zaten yazıyor.
    private var isNamedAfterAgent: Bool { thread.displayName == thread.agent.name }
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
        .onChange(of: isHovered && hintIsAbove) { _, isRaised in
            if isRaised { board.hintAbove = thread.id } else if board.hintAbove == thread.id { board.hintAbove = nil }
        }
        // Ekiptekileri `TeamView` işaretler.
        .onChange(of: thread.linkKey, initial: true) { _, key in if place == .solo { AgentLinks.shared.markSeen([key]) } }
        // Satıra basılıp okumaya geçilince imlecin çıktığı bildirilmez.
        .onDisappear { if board.hintAbove == thread.id { board.hintAbove = nil } }
    }

    /// Hem ekibin kendi listesine hem panelin listesine bakılır; üstte de yer yoksa altta kalır.
    nonisolated private static func needsHintAbove(_ name: GeometryProxy) -> Bool {
        let lists = [name.bounds(of: .scrollView), name.bounds(of: .named(CardBoard.space))].compactMap(\.self)
        // Yuvarlağın 2 noktası kesilse de yazı okunur.
        let isCutBelow = lists.contains { name.size.height + QuickHint.reach > $0.maxY + 2 }
        return isCutBelow && lists.allSatisfy { -QuickHint.reach >= $0.minY - 2 }
    }

    // MARK: - İçerik

    @ViewBuilder
    private var content: some View {
        if place == .member, thread.isPinned { PinMark() }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                // İmleçle kaydığı için basışı zemine geçmiyor, kendi düğmesi var.
                Button(action: onOpen) {
                    HStack(spacing: 8) {
                        if place == .solo {
                            Circle().fill(thread.agent.glowColor).frame(width: 8, height: 8)
                            if thread.isPinned { PinMark() }
                        }
                        CappedWidth(width: hasTightName ? 72 : 130) {
                            MarqueeText(thread.displayName, font: .system(size: 12, weight: .semibold))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isNamedAfterAgent ? thread.displayName : thread.displayName + ", " + thread.agent.name)
                if showsNewTag, !tagIsBelow { NewTag() }
            }
            if showsOpener, let opener = inbox.opener(of: thread) {
                openerName(opener)
            } else if showsNewTag, tagIsBelow {
                NewTag().padding(.leading, place == .solo ? 16 : 0)
            }
        }
        // Ajanın adı satırda yazmaz; nokta ve sohbetin adı üstünde ipucu olarak çıkar.
        .quickHint(thread.agent.name, isEnabled: !isNamedAfterAgent, alignment: .leading, isAbove: hintIsAbove)
        .onGeometryChange(for: Bool.self) { Self.needsHintAbove($0) } action: { hintIsAbove = $0 }
        // Ortadaki boş yer adı daraltmasın.
        .layoutPriority(1)
        MenuGlyph(thread: thread)
            .padding(.horizontal, -4)
        if let step = thread.steps.first {
            if step.questions.isEmpty {
                RowStepText(step: step, problem: place == .member ? step.problem : nil)
                    .allowsHitTesting(false)
                MoreStepsMark(thread: thread)
                StepButtons(thread: thread, step: step, isTight: place == .member)
            } else {
                question(step)
            }
        } else if let question = thread.shownClosingQuestion {
            closing(question)
        } else {
            middle
            status
        }
    }

    /// Eksiz yazılır, Türkçe ek her ada uymuyor.
    private func openerName(_ opener: AgentThread) -> some View {
        CappedWidth(width: hasTightName ? (isWide ? 110 : 72) : 150) {
            Text(loc("Açan: \(opener.displayName)"))
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
        }
        .allowsHitTesting(false)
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

    /// Kısa seçenekler satıra sığıyorsa düğmeleri burada (açıklaması ipucunda); değilse bütün panelde.
    @ViewBuilder
    private func question(_ step: AgentStep) -> some View {
        MoreStepsMark(thread: thread)
        ChoiceStrip(text: step.questions[0].text, choices: thread.shortOptions(of: step) ?? [], tint: thread.agent.glowColor,
                    isBusy: step.isAnswering, isLocked: lockedSteps.contains(step.id), onOpen: onOpen) { index in
            inbox.answer(thread: thread.id, step: step.id, option: index)
        }
    }

    /// Tur bittikten sonraki soru; cevabı sohbete mesaj olarak gider.
    @ViewBuilder
    private func closing(_ question: ClosingQuestion) -> some View {
        if thread.canAnswerClosing {
            ChoiceStrip(text: question.text, problem: place == .member ? problem : nil,
                        choices: question.choices.map { .init(label: $0, detail: nil) }, tint: thread.agent.glowColor,
                        isBusy: thread.isSending, isLocked: lockedSteps.contains(question.id), onOpen: onOpen) { index in
                inbox.send(question.choices[index], to: thread)
            }
        } else {
            RowText(question.text, isStrong: true)
            status
        }
    }
}
