//
//  ThreadCard.swift
//  NotchPoint
//

import SwiftUI

/// AI sekmesinde bir kartın başına kaydırma isteği (AgentsTab dinler, kartlar ister).
@Observable
final class CardScroller {
    private(set) var request: (id: String, serial: Int)?

    func scroll(to id: String) {
        request = (id, (request?.serial ?? 0) + 1)
    }
}

/// Bir ajan sohbetinin kartı (sadece son tur): senin son mesajın, durum, Gemini'nin soracağı işler (İzin ver /
/// Reddet), son cevap (kısa / tamamı) ve Yanıtla. Yeni cevap gelince eskisinin yerine geçer.
struct ThreadCard: View {
    let thread: AgentThread
    /// Uzun cevap ve mesajın tamamı: sağ üstteki ok düğmesiyle (ya da kısa hale tıklayınca) açılır/kapanır.
    @State private var isExpanded = false
    /// Kartın AI sekmesinin kaydırma alanındaki yeri.
    @State private var frameInScroll: CGRect = .zero

    static let scrollSpace = "agentsScroll"
    @Environment(CardScroller.self) private var scroller: CardScroller?

    private var inbox: AgentInbox { .shared }

    /// Uzun kart kaydırılırken ajan simgesi görünen alanın üstünde kalır (hangi ajanla konuştuğun belli olsun),
    /// kartın altına gelince onunla birlikte gider.
    private var iconOffset: CGFloat {
        let scrolledPast = -frameInScroll.minY + 4
        let room = frameInScroll.height - 26 - 14
        return min(max(0, scrolledPast), max(0, room))
    }
    private var trusted: Bool { AccessibilityAccess.shared.isTrusted }

    private var canReply: Bool {
        thread.phase != .working && thread.agent == .antigravity && trusted
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AgentBadgeIcon(agent: thread.agent, symbol: badge.symbol, tint: badge.tint)
                .offset(y: iconOffset)
            VStack(alignment: .leading, spacing: 4) {
                header
                if let message = thread.userMessage {
                    UserMessageView(text: message, tint: thread.agent.glowColor, isExpanded: $isExpanded)
                }
                ForEach(thread.steps) { step in
                    StepRow(threadID: thread.id, step: step, trusted: trusted)
                }
                if thread.phase == .working, thread.steps.isEmpty {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text(loc("Çalışıyor…"))
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                }
                if let response = thread.response {
                    ResponseView(text: response, isExpanded: $isExpanded)
                }
                if canReply {
                    ReplyComposer(thread: thread)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                cornerButton("arrow.up.forward.app", help: loc("Gemini'de aç")) { inbox.openInGemini(thread.id) }
                cornerButton("xmark", help: loc("Kapat")) { inbox.dismissThread(thread.id) }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.07)))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.scrollSpace)) } action: { frameInScroll = $0 }
        // Kapatınca kartın başı görünmüyorsa oraya dön.
        .onChange(of: isExpanded) { _, expanded in
            if !expanded, frameInScroll.minY < 0 { scroller?.scroll(to: thread.id) }
        }
    }

    private var canExpand: Bool {
        ResponseView.isLong(thread.response) || UserMessageView.isLong(thread.userMessage)
    }

    private func cornerButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.5))
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(verbatim: thread.agent.name)
                .fontWeight(.semibold)
            Text(title)
                .foregroundStyle(.white.opacity(0.7))
            if thread.phase == .working {
                Text(thread.phaseSince, style: .relative)
                    .foregroundStyle(.white.opacity(0.4))
            } else {
                Text(thread.updated, style: .time)
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
        .font(.system(size: 12))
    }

    private var title: String {
        if thread.isWaiting { return loc("Onay bekliyor") }
        switch thread.phase {
        case .working: return loc("Çalışıyor")
        case .finished: return loc("İşini bitirdi")
        case .failed: return loc("Hata verdi")
        case .stopped: return loc("Durdu")
        }
    }

    private var badge: (symbol: String, tint: Color) {
        if thread.isWaiting { return ("hand.raised.fill", .orange) }
        switch thread.phase {
        case .working: return ("ellipsis", .blue)
        case .finished: return ("checkmark", .green)
        case .failed: return ("exclamationmark", .red)
        case .stopped: return ("stop.fill", .gray)
        }
    }
}

/// Son mesajın: sağa yaslı, ajanın renginde soluk bir sohbet baloncuğu (Mesajlar gibi); Gemini'nin cevabı
/// solda düz kalır, ikisi karışmaz. İki satır, tıklayınca tamamı.
private struct UserMessageView: View {
    let text: String
    let tint: Color
    @Binding var isExpanded: Bool

    static func isLong(_ text: String?) -> Bool {
        guard let text else { return false }
        return text.count > 90 || text.contains("\n")
    }

    var body: some View {
        HStack {
            Spacer(minLength: 60)
            Text(verbatim: text)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(isExpanded ? nil : 2)
                .fixedSize(horizontal: false, vertical: isExpanded)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 12,
                                                   bottomTrailingRadius: 4, topTrailingRadius: 12)
                    .fill(tint.opacity(0.28)))
                .contentShape(Rectangle())
                .onTapGesture { isExpanded.toggle() }
                .help(loc("Senin mesajın"))
        }
        .padding(.bottom, 2)
    }
}

/// Gemini'nin soracağı tek iş: başlık, komut/yol (tıklayınca tamamı), İzin ver / Reddet.
private struct StepRow: View {
    let threadID: AgentThread.ID
    let step: AgentStep
    let trusted: Bool
    @State private var isExpanded = false

    private func answer(_ answer: GeminiApprovalPresser.Answer) {
        AgentInbox.shared.answerGemini(thread: threadID, step: step.id, answer: answer)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(step.title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.orange.opacity(0.9))
            Text(verbatim: step.target)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(isExpanded ? nil : 2)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: isExpanded)
                .contentShape(Rectangle())
                .onTapGesture { isExpanded.toggle() }
                .help(isExpanded ? loc("Kısalt") : loc("Tamamını göster"))
            if trusted {
                buttons
            } else {
                Text(loc("Onayı Gemini uygulamasında ver."))
                Text(loc("Buradan onay/ret vermek için Ayarlar › AI'dan NotchPoint'e izin verebilirsin."))
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(.white.opacity(0.5))
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(.orange.opacity(0.08)))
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

/// Son cevap. Uzunsa kısa hali ~3 satır (alttan solar); cevabın üzerine gelince hafifçe parlar ve altta soluk
/// bir ⌄ belirir, herhangi bir yerine tıklayınca açılır. Açıkken tam boy; altta ⌃ ile kapanır.
private struct ResponseView: View {
    let text: String
    @Binding var isExpanded: Bool
    @State private var isHovered = false

    static func isLong(_ text: String?) -> Bool {
        guard let text else { return false }
        return text.count > 160 || text.contains("\n")
    }

    var body: some View {
        let isLong = Self.isLong(text)
        VStack(alignment: .leading, spacing: 2) {
            if isExpanded {
                // Kendi kaydırma alanı yok: iç içe kaydırmada cevabın sonunda kaydırma takılıp yanıt çubuğuna
                // inmek için yeniden kaydırmak gerekiyordu. Açık cevap tam boy, sekmenin kaydırması taşır.
                MarkdownBlocks(text: text)
                    .textSelection(.enabled)
            } else {
                MarkdownBlocks(text: text)
                    .frame(maxHeight: isLong ? 46 : nil, alignment: .top)
                    .clipped()
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.6),
                                                 .init(color: .black.opacity(isLong ? 0 : 1), location: 1)],
                                         startPoint: .top, endPoint: .bottom))
            }
            if isLong {
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(isHovered ? 0.7 : 0.3))
                    .frame(maxWidth: .infinity)
                    .frame(height: 14)
            }
        }
        .padding(isLong ? 6 : 0)
        .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(isLong && isHovered ? 0.06 : 0)))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            guard isLong else { return }
            withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
        }
        .padding(.horizontal, isLong ? -6 : 0)
        .font(.system(size: 11))
        .foregroundStyle(.white.opacity(0.75))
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

/// Yanıt kutusu: kartın altında hep duran tek çubuk (sohbet uygulamalarındaki mesaj satırı gibi): solda yazı,
/// sağda ajanın renginde gönder düğmesi. Yazı uzadıkça çubuk büyür (en fazla 5 satır). ⏎ gönderir, ⇧⏎ alt satır
/// (ReplyTextView). Taslak modelde tutulur (panel kapanıp açılınca kaybolmasın).
private struct ReplyComposer: View {
    let thread: AgentThread
    @State private var textHeight: CGFloat = 15

    private var inbox: AgentInbox { .shared }

    private var canSend: Bool {
        !thread.isSending && !thread.replyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var draft: Binding<String> {
        Binding(get: { thread.replyDraft }, set: { inbox.setReplyDraft(thread.id, $0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .bottom, spacing: 8) {
                ReplyTextView(text: draft, height: $textHeight, focusOnAppear: false) {
                    if canSend { inbox.sendReply(thread.id) }
                }
                .frame(height: textHeight)
                .overlay(alignment: .topLeading) {
                    if thread.replyDraft.isEmpty {
                        Text(loc("Gemini'ye yaz…"))
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.35))
                            .allowsHitTesting(false)
                    }
                }
                .padding(.vertical, 6)
                if thread.isSending {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 24, height: 24)
                } else {
                    Button {
                        inbox.sendReply(thread.id)
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white.opacity(canSend ? 1 : 0.5))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(canSend ? thread.agent.glowColor : .white.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .help(loc("Gönder"))
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.1)))
            .disabled(thread.isSending)
            if let problem = thread.replyProblem {
                Text(problem)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
        }
        .padding(.top, 4)
    }
}
