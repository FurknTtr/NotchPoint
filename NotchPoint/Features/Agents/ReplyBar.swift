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
    let onSend: () -> Void

    @State private var textHeight: CGFloat = 15

    private var canSend: Bool {
        !isSending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ReplyTextView(text: $text, height: $textHeight, focusOnAppear: false) {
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
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.1)))
        .disabled(isSending)
    }
}
