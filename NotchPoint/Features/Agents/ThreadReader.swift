//
//  ThreadReader.swift
//  NotchPoint
//

import SwiftUI

/// Satıra basınca bütün paneli kaplayan sohbet (sadece son tur): bekleyen işler, senin mesajın, cevabın tamamı ve yanıt
/// yeri. Başka sohbetlerde bekleyen varsa başlıkta sayısı yazar.
struct ThreadReader: View {
    let thread: AgentThread

    @Environment(CardBoard.self) private var board
    @Environment(\.lockedSteps) private var lockedSteps
    @State private var visibleHeight: CGFloat = 0
    /// İlk bekleyen isteğin boyu.
    @State private var requestHeight: CGFloat = 0

    private var inbox: AgentInbox { .shared }
    private var question: AgentStep? { thread.steps.first { !$0.questions.isEmpty } }

    /// Beklerken mesajın isteğin üstünde durur, altta cevaptan başka bir şey kalmaz.
    private var hasConversation: Bool { !thread.isWaiting || thread.response != nil }

    var body: some View {
        VStack(spacing: 8) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if thread.isWaiting { requests }
                        // Soruda altına bir şey gelmez.
                        if question == nil, hasConversation { conversation }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { visibleHeight = $0 }
                // Üstündeki uzun metin isteği ekrandan itmesin: açılışta (metin sonradan gelirse o zaman da) istek görünür.
                .task(id: [thread.steps.first?.id.uuidString, thread.steps.first?.preface]) {
                    guard let step = thread.steps.first else { return }
                    // Ölçü ilk yerleşimden sonra gelir.
                    try? await Task.sleep(for: .milliseconds(50))
                    if !Task.isCancelled { proxy.scrollTo(Self.requestID(step), anchor: requestHeight > visibleHeight ? .top : .bottom) }
                }
            }
            if thread.canReply { ReplyComposer(thread: thread) }
        }
    }

    /// `step.id` olmaz: `ForEach`'in kimliğiyle aynı, kaydırma isteğin üstündeki metne gidiyor.
    private static func requestID(_ step: AgentStep) -> String { "istek " + step.id.uuidString }

    /// Bekleyen istekler: mesajın, ajanın istemeden hemen önce yazdığı ve isteğin kendisi.
    @ViewBuilder
    private var requests: some View {
        ForEach(Array(thread.steps.enumerated()), id: \.element.id) { index, step in
            // Aynı anda istenen işlerin metni ortak, bir kez yazılır.
            let preface = index > 0 && thread.steps[index - 1].preface == step.preface ? nil : step.preface
            let message = index == 0 ? thread.userMessage : nil
            if message != nil || preface != nil {
                VStack(alignment: .leading, spacing: 8) {
                    if let message { UserMessageView(text: message, sender: thread.messageSender, lines: 1) }
                    if let preface { ResponseView(text: preface) }
                }
                .messageBox()
            }
            Group {
                if step.questions.isEmpty {
                    StepRow(thread: thread, step: step)
                } else {
                    AgentQuestionView(threadID: thread.id, step: step, agent: thread.agent, canAnswer: thread.canAnswerQuestions)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if index == 0 { requestHeight = $0 } }
            .id(Self.requestID(step))
        }
    }

    private var conversation: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message = thread.userMessage, !thread.isWaiting {
                UserMessageView(text: message, sender: thread.messageSender, lines: thread.messageSender == nil ? 2 : 1)
            }
            if thread.phase == .working, thread.steps.isEmpty { WorkingRow(thread: thread) }
            if let response = thread.response { ResponseView(text: response) }
            if thread.phase != .working, let question = thread.closingQuestion {
                ClosingQuestionView(question: question, isDisabled: thread.isSending || lockedSteps.contains(question.id),
                                    answerHint: closingHint, needsAccess: thread.needsAccessForClosing,
                                    onChoose: thread.canAnswerClosing ? { inbox.send($0, to: thread) } : nil) { inbox.open(thread) }
                // Yanıt yeri varken sorun orada yazar.
                if !thread.canReply, let problem = thread.replyProblem {
                    Text(problem)
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                }
            }
        }
        .messageBox()
    }

    /// Soru buradan cevaplanamıyorsa nerede cevaplanacağı.
    private var closingHint: String {
        switch (thread.agent == .codex, thread.needsAccessForClosing) {
        case (true, true): loc("Cevabını Codex'te ver ya da buradan cevaplamak için NotchPoint'e izin ver.")
        case (true, false): loc("Cevabını Codex'te ver.")
        case (false, true): loc("Cevabını Claude'da ver ya da buradan cevaplamak için NotchPoint'e izin ver.")
        case (false, false): loc("Cevabını Claude'da ver.")
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            RowGlyphButton(symbol: "chevron.left", title: loc("Geri"), action: { board.reading = nil })
            if let lead = inbox.lead(of: thread) {
                Text(verbatim: lead.displayName + " ›")
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
                    .frame(maxWidth: 160)
                    .fixedSize(horizontal: true, vertical: false)
            }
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
                if let step = question ?? thread.steps.first {
                    // İsteğin geldiği andan; ajan saatlerdir çalışıyor olabilir.
                    Text(step.date, style: .relative)
                } else if thread.phase == .working {
                    Text(thread.phaseSince, style: .relative)
                } else {
                    Text(thread.updated, style: .time)
                }
            }
            .foregroundStyle(.white.opacity(0.5))
            .fixedSize()
            if waitingElsewhere > 0 {
                Button(loc("\(waitingElsewhere) izin daha bekliyor")) { board.reading = nil }
                    .buttonStyle(RowButtonStyle(isTight: true))
                    .padding(.leading, 6)
            }
        }
        .font(.system(size: 11))
        .frame(height: 24)
    }

    /// Diğer sohbetlerde bekleyen izin ve sorular.
    private var waitingElsewhere: Int {
        inbox.threads.filter { $0.id != thread.id }.map(\.steps.count).reduce(0, +)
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

private extension View {
    /// Mesajların ve cevabın zemini.
    func messageBox() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.07)))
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

/// Son mesaj (senin ya da başka bir ajanın): soluk; uzunsa ilk `lines` satırı görünür, basınca tamamı.
private struct UserMessageView: View {
    let text: String
    /// Mesajı yazan başka bir ajansa adı.
    let sender: String?
    let lines: Int
    @State private var isExpanded = false
    @State private var isHovered = false

    private var isLong: Bool { text.count > 80 * lines || text.contains("\n") }

    var body: some View {
        // Kısa hâli tek paragraf: ilk satırı kısa mesajda da bir şey anlatsın.
        let shown = isExpanded ? text : text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        Text(sender.map { "\($0): \(shown)" } ?? loc("Sen: \(shown)"))
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(isLong && isHovered ? 0.8 : 0.5))
            .lineLimit(isExpanded ? nil : lines)
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .onTapGesture { if isLong { isExpanded.toggle() } }
            // Okurken yeni mesaj gelirse o da kısa başlar.
            .onChange(of: text) { isExpanded = false }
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
