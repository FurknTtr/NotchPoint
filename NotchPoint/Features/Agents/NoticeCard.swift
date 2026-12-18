//
//  NoticeCard.swift
//  NotchPoint
//

import SwiftUI

/// Ajan bildirimi: Gemini'de onay bekleyen bir iş (komut/dosya yolu, İzin ver / Reddet) ya da ajanın işini
/// bitirmesi (son cevabı + Yanıtla). Cevap önce kısa görünür, tıklayınca tamamı açılır; yanıt yazmadan önce
/// okunabilsin diye.
struct NoticeCard: View {
    let notice: AgentNotice
    @State private var isExpanded = false
    @FocusState private var isReplyFocused: Bool

    private var inbox: AgentInbox { .shared }
    private var isFinished: Bool { notice.command == nil }

    private var canReply: Bool {
        isFinished && notice.conversationID != nil && notice.agent == .antigravity && AccessibilityAccess.shared.isTrusted
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AgentBadgeIcon(
                agent: notice.agent,
                symbol: isFinished ? "checkmark" : "hand.raised.fill",
                tint: isFinished ? .green : .orange
            )
            VStack(alignment: .leading, spacing: 3) {
                header
                if let command = notice.command {
                    commandText(command)
                    if AccessibilityAccess.shared.isTrusted {
                        approvalButtons
                    } else {
                        hint(loc("Onayı Gemini uygulamasında ver."))
                        hint(loc("Buradan onay/ret vermek için Ayarlar › AI'dan NotchPoint'e izin verebilirsin."))
                    }
                }
                if let response = notice.excerpt {
                    responseText(response)
                }
                if canReply {
                    replyArea
                }
            }
            Spacer(minLength: 0)
            Button {
                inbox.dismissNotice(notice.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.07)))
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(verbatim: notice.agent.name)
                .fontWeight(.semibold)
            Text(notice.title)
                .foregroundStyle(.white.opacity(0.7))
            Text(notice.date, style: .time)
                .foregroundStyle(.white.opacity(0.4))
        }
        .font(.system(size: 12))
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10))
            .foregroundStyle(.white.opacity(0.5))
    }

    // MARK: - Onay bekleyen iş

    /// Uzun komut/yol kısaltılır; tıklayınca tamamı açılır, tekrar tıklayınca kapanır.
    private func commandText(_ command: String) -> some View {
        Text(verbatim: command)
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(.white.opacity(0.8))
            .lineLimit(isExpanded ? nil : 2)
            .truncationMode(.middle)
            .fixedSize(horizontal: false, vertical: isExpanded)
            .contentShape(Rectangle())
            .onTapGesture { isExpanded.toggle() }
            .help(isExpanded ? loc("Kısalt") : loc("Tamamını göster"))
    }

    private func answer(_ answer: GeminiApprovalPresser.Answer) {
        inbox.answerGemini(notice.id, answer: answer)
    }

    /// Gemini'nin kendi sorusuna basar.
    private var approvalButtons: some View {
        HStack {
            problemText
            Spacer(minLength: 8)
            if notice.isAnswering {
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
        .disabled(notice.isAnswering)
        .padding(.top, 4)
    }

    @ViewBuilder
    private var problemText: some View {
        if let problem = notice.problem {
            Text(problem)
                .font(.system(size: 10))
                .foregroundStyle(.orange)
                .lineLimit(2)
        }
    }

    // MARK: - Bitti: cevap + Yanıtla

    /// Kısa hali 3 satır; tıklayınca tamamı (uzunsa kendi içinde kaydırılır).
    private func responseText(_ response: String) -> some View {
        let isLong = response.count > 160 || response.contains("\n")
        return VStack(alignment: .leading, spacing: 2) {
            if isExpanded {
                ScrollView {
                    MarkdownBlocks(text: response)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 220)
            } else {
                // Kısa hal: ilk ~3 satır, alt kenarı solarak kesilir.
                MarkdownBlocks(text: response)
                    .frame(maxHeight: isLong ? 46 : nil, alignment: .top)
                    .clipped()
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.6),
                                                 .init(color: .black.opacity(isLong ? 0 : 1), location: 1)],
                                         startPoint: .top, endPoint: .bottom))
            }
            if isLong {
                Button(isExpanded ? loc("Kısalt") : loc("Tamamını göster")) { isExpanded.toggle() }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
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

    private var draft: Binding<String> {
        Binding(get: { notice.replyDraft }, set: { inbox.setReplyDraft(notice.id, $0) })
    }

    private var canSend: Bool {
        !notice.isAnswering && !notice.replyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Mesaj kutusu: yuvarlak köşeli koyu alan, üstte çok satırlı yazı, altta solda Vazgeç, sağda ajanın
    /// renginde yuvarlak gönder düğmesi (kullanıcının gösterdiği sohbet kutusu gibi). ⏎ gönderir.
    @ViewBuilder
    private var replyArea: some View {
        if notice.isReplying {
            VStack(alignment: .leading, spacing: 4) {
                VStack(alignment: .leading, spacing: 8) {
                    TextField(loc("Gemini'ye yaz…"), text: draft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .lineLimit(1...5)
                        .focused($isReplyFocused)
                        .onSubmit { if canSend { inbox.sendReply(notice.id) } }
                    HStack {
                        Button {
                            inbox.setReplying(notice.id, false)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.6))
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(loc("Vazgeç"))
                        Spacer()
                        if notice.isAnswering {
                            ProgressView().controlSize(.small)
                        }
                        Button {
                            inbox.sendReply(notice.id)
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 26, height: 26)
                                .background(RoundedRectangle(cornerRadius: 7).fill(notice.agent.glowColor.opacity(canSend ? 1 : 0.35)))
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                        .help(loc("Gönder"))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.12)))
                .disabled(notice.isAnswering)
                problemText
            }
            .padding(.top, 4)
            .onAppear { isReplyFocused = true }
        } else {
            Button(loc("Yanıtla")) { inbox.setReplying(notice.id, true) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.top, 4)
        }
    }
}
