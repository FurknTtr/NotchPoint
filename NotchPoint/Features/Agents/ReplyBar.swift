//
//  ReplyBar.swift
//  NotchPoint
//

import SwiftUI

/// Tek çubuk halinde yazı alanı (sohbet uygulamalarındaki mesaj satırı gibi): solda yazı, sağda ajanın renginde
/// gönder düğmesi. Yazı uzadıkça çubuk büyür (en fazla 5 satır). ⏎ gönderir, ⇧⏎ alt satır (ReplyTextView).
struct ReplyBar: View {
    @Binding var text: String
    let placeholder: String
    let tint: Color
    var isSending = false
    var focusOnAppear = false
    let onSend: () -> Void

    @State private var textHeight: CGFloat = 15

    private var canSend: Bool {
        !isSending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ReplyTextView(text: $text, height: $textHeight, focusOnAppear: focusOnAppear) {
                if canSend { onSend() }
            }
            .frame(height: textHeight)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.35))
                        .allowsHitTesting(false)
                }
            }
            .padding(.vertical, 6)
            if isSending {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 24, height: 24)
            } else {
                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(canSend ? tint.readableForeground : .white.opacity(0.5))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(canSend ? tint : .white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .help(loc("Gönder"))
            }
        }
        .replyBox()
        .disabled(isSending)
    }
}

extension View {
    /// Yanıt çubuğunun kutusu; izin yokken yerinde duran izin satırı da bunu kullanır.
    func replyBox() -> some View {
        // Tek satırlık yazının boyu: yazı alanı olmayan kutu da aynı boyda dursun.
        frame(minHeight: 27)
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.1)))
    }
}

/// Yanıt kutusu: hep altta durur. Taslak modelde tutulur (panel kapanıp açılınca kaybolmasın).
struct ReplyComposer: View {
    let thread: AgentThread
    var focusOnAppear = false

    private var inbox: AgentInbox { .shared }

    private var placeholder: String {
        switch thread.agent {
        case .claudeCode: loc("Claude'a yaz…")
        case .antigravity: loc("Gemini'ye yaz…")
        case .codex: loc("Codex'e yaz…")
        }
    }

    private var draft: Binding<String> {
        Binding(get: { thread.replyDraft }, set: { inbox.setReplyDraft(thread.id, $0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ReplyBar(text: draft, placeholder: placeholder, tint: thread.agent.glowColor,
                     isSending: thread.isSending, focusOnAppear: focusOnAppear) {
                inbox.sendReply(thread.id)
            }
            if let problem = thread.replyProblem {
                Text(problem)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
        }
    }
}
