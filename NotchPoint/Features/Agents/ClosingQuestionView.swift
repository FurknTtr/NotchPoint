//
//  ClosingQuestionView.swift
//  NotchPoint
//

import SwiftUI

/// Tur sonundaki soru ve seçenekleri, Claude uygulamasındaki kutu gibi. `onChoose` varsa seçenekler düğmedir ve
/// sohbete mesaj olarak gider; yoksa (izin yok, oturum terminalde) kutuya tıklayınca cevap verilecek uygulama açılır.
struct ClosingQuestionView: View {
    let question: ClosingQuestion
    let isSending: Bool
    let onChoose: ((String) -> Void)?
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(verbatim: question.text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.95))
                .fixedSize(horizontal: false, vertical: true)
            if let onChoose {
                HStack(spacing: 8) {
                    ForEach(question.choices.indices, id: \.self) { index in
                        ChoiceButton(title: question.choices[index], isPrimary: index == 0) { onChoose(question.choices[index]) }
                    }
                }
                .disabled(isSending)
                .opacity(isSending ? 0.5 : 1)
            } else {
                if !question.choices.isEmpty {
                    Text(verbatim: question.choices.joined(separator: "  ·  "))
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.65))
                }
                Label(loc("Cevabını Claude'da ver."), systemImage: "arrow.up.forward.app")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.12)))
        .contentShape(Rectangle())
        .onTapGesture { if onChoose == nil { onOpen() } }
        .padding(.top, 2)
    }
}

/// İlk seçenek (ajanın önerisi) açık renk, diğerleri koyu.
private struct ChoiceButton: View {
    let title: String
    let isPrimary: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isPrimary ? .black.opacity(0.85) : .white.opacity(0.9))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7)
                    .fill(.white.opacity(isPrimary ? (isHovered ? 1 : 0.9) : (isHovered ? 0.24 : 0.15))))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
