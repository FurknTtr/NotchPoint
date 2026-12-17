//
//  AgentCards.swift
//  NotchPoint
//

import SwiftUI

/// Ajanın onay isteği: ne yapmak istediği + İzin ver / Reddet.
struct ApprovalCard: View {
    let approval: PendingApproval

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(.orange)
                Text(verbatim: approval.agent.name)
                    .fontWeight(.semibold)
                Text(approval.action)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .font(.system(size: 12))

            Text(verbatim: approval.detail)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white)
                .lineLimit(3)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.35)))

            HStack {
                if let summary = approval.summary {
                    Text(verbatim: summary)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Button(loc("Reddet")) {
                    AgentInbox.shared.decide(approval.id, allow: false)
                }
                .buttonStyle(.bordered)
                Button(loc("İzin ver")) {
                    AgentInbox.shared.decide(approval.id, allow: true)
                }
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.orange.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.orange.opacity(0.35)))
    }
}

/// Ajan işini bitirdi / durdu (son cevabın başıyla) ya da Gemini'de onay bekleyen bir iş var (komut/dosya yolu).
struct NoticeCard: View {
    let notice: AgentNotice
    @State private var isExpanded = false

    private func answer(_ answer: GeminiApprovalPresser.Answer) {
        AgentInbox.shared.answerGemini(notice.id, answer: answer)
    }

    /// Gemini'nin kendi sorusuna basar.
    private var geminiAnswerButtons: some View {
        HStack {
            if let problem = notice.problem {
                Text(problem)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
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

    private var excerpt: AttributedString? {
        guard let text = notice.excerpt else { return nil }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: notice.command == nil ? "checkmark.circle.fill" : "hand.raised.fill")
                .foregroundStyle(notice.command == nil ? .green : .orange)
                .font(.system(size: 13))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(verbatim: notice.agent.name)
                        .fontWeight(.semibold)
                    Text(notice.title)
                        .foregroundStyle(.white.opacity(0.7))
                    Text(notice.date, style: .time)
                        .foregroundStyle(.white.opacity(0.4))
                }
                .font(.system(size: 12))
                if let command = notice.command {
                    // Uzun komut/yol kısaltılır; tıklayınca tamamı açılır, tekrar tıklayınca kapanır.
                    Text(verbatim: command)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(isExpanded ? nil : 2)
                        .truncationMode(.middle)
                        .fixedSize(horizontal: false, vertical: isExpanded)
                        .contentShape(Rectangle())
                        .onTapGesture { isExpanded.toggle() }
                        .help(isExpanded ? loc("Kısalt") : loc("Tamamını göster"))
                    if AccessibilityAccess.shared.isTrusted {
                        geminiAnswerButtons
                    } else {
                        Text(loc("Onayı Gemini uygulamasında ver."))
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.5))
                        Text(loc("Buradan onay/ret vermek için Ayarlar › AI'dan NotchPoint'e izin verebilirsin."))
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                if let excerpt {
                    Text(excerpt)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            Button {
                AgentInbox.shared.dismissNotice(notice.id)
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
}
