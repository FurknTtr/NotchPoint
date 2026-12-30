//
//  ThreadReader.swift
//  NotchPoint
//

import SwiftUI

/// Satıra basınca bütün paneli kaplayan sohbet (sadece son tur): bekleyen işler, senin mesajın, cevabın tamamı ve yanıt
/// yeri. Başka sohbetlerin bekleyenleri üstte, burada da tek tıkla cevaplanır.
struct ThreadReader: View {
    let thread: AgentThread
    /// İzin ya da cevap bekleyen diğer sohbetler.
    let waiting: [AgentThread]

    @Environment(CardBoard.self) private var board
    @State private var width: CGFloat = 0

    private var inbox: AgentInbox { .shared }
    private var question: AgentStep? { thread.steps.first { !$0.questions.isEmpty } }

    /// Mesajı bilinmeyen sohbetin ilk izninde henüz yazacak bir şey yok.
    private var hasConversation: Bool {
        thread.userMessage != nil || thread.response != nil || thread.steps.isEmpty
    }

    var body: some View {
        VStack(spacing: 8) {
            header
            // Düğmenin ipucu altındaki yazının üstüne taşar.
            if !waiting.isEmpty { waitingRows.zIndex(1) }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let question {
                        AgentQuestionView(threadID: thread.id, step: question, agent: thread.agent,
                                          canAnswer: thread.agent == .claudeCode || AccessibilityAccess.shared.isTrusted)
                    }
                    ForEach(thread.steps.filter(\.questions.isEmpty)) { StepRow(thread: thread, step: $0) }
                    // Soru bütün paneli alır.
                    if question == nil, hasConversation { conversation }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
            if thread.canReply { ReplyComposer(thread: thread) }
        }
    }

    @ViewBuilder
    private var conversation: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message = thread.userMessage { UserMessageView(text: message, sender: thread.messageSender) }
            if thread.phase == .working, thread.steps.isEmpty { WorkingRow(thread: thread) }
            if let response = thread.response { ResponseView(text: response) }
            if thread.phase != .working, let question = thread.closingQuestion {
                ClosingQuestionView(question: question, isSending: thread.isSending,
                                    answerHint: thread.agent == .codex ? loc("Cevabını Codex'te ver.") : loc("Cevabını Claude'da ver."),
                                    onChoose: thread.canReply ? { inbox.send($0, to: thread) } : nil) { inbox.open(thread) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.07)))
    }

    private var header: some View {
        HStack(spacing: 6) {
            RowGlyphButton(symbol: "chevron.left", title: loc("Geri"), action: { board.reading = nil })
            MarqueeText(thread.displayName, font: .system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.95))
            if thread.displayName != thread.agent.name {
                Text(verbatim: thread.agent.name)
                    .foregroundStyle(.white.opacity(0.45))
                    .fixedSize()
            }
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                Text(status)
                if thread.phase == .working {
                    Text(thread.phaseSince, style: .relative)
                } else {
                    Text(thread.updated, style: .time)
                }
            }
            .foregroundStyle(.white.opacity(0.5))
            .fixedSize()
            if let team = inbox.groups.first(where: { $0.threads.contains { $0.id == thread.id } }), !team.members.isEmpty {
                AgentEmblems(threads: team.members, width: width * 0.3)
                    .padding(.leading, 6)
            }
        }
        .font(.system(size: 11))
        .frame(height: 22)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// İkiye kadar olduğu gibi; fazlası kendi içinde kayar, okunacak yer kalsın.
    @ViewBuilder
    private var waitingRows: some View {
        let rows = VStack(spacing: 6) {
            ForEach(Array(waiting.enumerated()), id: \.element.id) { index, other in
                ThreadRow(thread: other, place: .reader)
                    .zIndex(Double(-index))
            }
        }
        if waiting.count <= 2 {
            rows
        } else {
            ScrollView { rows }
                .scrollIndicators(.never)
                .frame(height: 100)
        }
    }

    private var status: String {
        if question != nil { return loc("Cevap bekliyor") }
        if thread.isWaiting { return loc("Onay bekliyor") }
        switch thread.phase {
        case .working: return loc("Çalışıyor")
        case .finished: return loc("İşini bitirdi")
        case .failed: return loc("Hata verdi")
        case .stopped: return loc("Durdu")
        }
    }
}

/// "Çalışıyor…" ve durdurma düğmesi (ajanın kendi düğmesine basar, Erişilebilirlik izni gerekir).
private struct WorkingRow: View {
    let thread: AgentThread

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.mini)
                Text(thread.isStopping ? loc("Durduruluyor…") : loc("Çalışıyor…"))
                if thread.canStop {
                    Button(loc("Durdur")) { AgentInbox.shared.stop(thread) }
                        .buttonStyle(RowButtonStyle())
                        .disabled(thread.isStopping)
                }
            }
            if let problem = thread.stopProblem {
                Text(problem).foregroundStyle(.orange)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.white.opacity(0.55))
    }
}

/// Son mesaj (senin ya da başka bir ajanın): cevabın üstünde soluk; uzunsa iki satırı görünür, basınca tamamı.
private struct UserMessageView: View {
    let text: String
    /// Mesajı yazan başka bir ajansa adı.
    let sender: String?
    @State private var isExpanded = false
    @State private var isHovered = false

    private var isLong: Bool { text.count > 160 || text.contains("\n") }

    var body: some View {
        Text(sender.map { "\($0): \(text)" } ?? loc("Sen: \(text)"))
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(isLong && isHovered ? 0.8 : 0.5))
            .lineLimit(isExpanded ? nil : 2)
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .onTapGesture { if isLong { isExpanded.toggle() } }
    }
}

/// Son cevabın tamamı.
private struct ResponseView: View {
    let text: String

    var body: some View {
        MarkdownBlocks(text: text)
            .textSelection(.enabled)
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.85))
            .tint(.blue)
            // Bağlantılar (dosya dahil) varsayılan uygulamayla açılır; panel öne geçmeyen bir pencere olduğu için
            // açma işini açıkça yapıyoruz.
            .environment(\.openURL, OpenURLAction { url in
                // Gemini bazen şemasız yol veriyor ("/Users/…/x.png"): dosya yolu olarak aç.
                let target = url.scheme == nil ? URL(fileURLWithPath: url.path) : url
                NSWorkspace.shared.open(target)
                return .handled
            })
    }
}
