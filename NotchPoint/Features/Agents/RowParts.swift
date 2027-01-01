//
//  RowParts.swift
//  NotchPoint
//

import SwiftUI

/// Satırın ortasındaki tek satırlık yazı; sığmayanı "…" ile kesilir.
struct RowText: View {
    let text: String
    /// Soru özetten daha parlak.
    let isStrong: Bool

    init(_ text: String, isStrong: Bool) {
        self.text = text
        self.isStrong = isStrong
    }

    var body: some View {
        Text(verbatim: text.split(whereSeparator: \.isNewline).joined(separator: " "))
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(isStrong ? 0.9 : 0.7))
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(false)
    }
}

/// Neyin onaylandığı: komut tek başına; dosya yolu gibi hedeflerde üstünde ne yapılacağı da yazar (silmek mi, okumak mı).
struct RowStepText: View {
    let step: AgentStep
    /// Cevap gidemediyse nedeni; boyu sabit yerlerde (ekip) başlığın yerine geçer.
    var problem: String?
    /// Komutun en çok kaç satırı görünsün.
    var lines = 1

    /// İsteyen yardımcının adı ve (komutta değil) ne yapılacağı.
    private var heading: String? {
        let parts = [step.agentName, step.isCommand || step.tool != nil ? nil : step.title].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let heading = problem ?? heading {
                Text(heading)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(problem == nil ? AnyShapeStyle(.white.opacity(0.9)) : AnyShapeStyle(.orange))
                    .lineLimit(1)
            }
            if let tool = step.tool {
                let name = Text(verbatim: tool.name)
                    .fontWeight(.medium)
                    .foregroundStyle(.white.opacity(0.95))
                // Yer yetmezse önce değer kısalır; birkaç harfi bile sığmıyorsa hiç yazmaz.
                ViewThatFits(in: .horizontal) {
                    if let value = tool.value {
                        HStack(spacing: 8) {
                            name.fixedSize()
                            Text(verbatim: value)
                                .foregroundStyle(.white.opacity(0.5))
                                .frame(minWidth: 40, idealWidth: 40, maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    name
                }
                .font(.system(size: heading == nil && problem == nil ? 11 : 10))
                .lineLimit(1)
            } else if !step.isPlan {
                Text(verbatim: step.target.split(whereSeparator: \.isNewline).joined(separator: " "))
                    .font(.system(size: heading == nil && problem == nil ? 11 : 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
                    .truncationMode(.middle)
                    .lineLimit(lines)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, lines > 1 ? 4 : 0)
        .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7).fill(.black.opacity(0.6)))
    }
}

/// Aynı sohbette sırada bekleyen diğer işler: "+1".
struct MoreStepsMark: View {
    let thread: AgentThread

    var body: some View {
        if thread.steps.count > 1 {
            Text(verbatim: "+\(thread.steps.count - 1)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .fixedSize()
                .allowsHitTesting(false)
        }
    }
}

/// Soru ve kısa seçenekleri. Seçenek yoksa ya da satıra sığmıyorsa "Cevapla" okuma görünümünü açar.
struct ChoiceStrip: View {
    let text: String
    /// Cevap gidemediyse nedeni; boyu sabit yerlerde (ekip) sorunun yerine geçer.
    var problem: String?
    let choices: [AgentQuestion.Option]
    let tint: Color
    let isBusy: Bool
    /// Yerine yeni geldi, daha basılmaz (`StepLock`).
    var isLocked = false
    let onOpen: () -> Void
    let onChoose: (Int) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if !choices.isEmpty {
                strip {
                    ForEach(choices.indices, id: \.self) { index in
                        Button(choices[index].label) { onChoose(index) }
                            .buttonStyle(RowButtonStyle(tint: index == 0 ? tint : nil))
                            .quickHint(choices[index].detail ?? "", isEnabled: !(choices[index].detail ?? "").isEmpty,
                                       alignment: .trailing, maxWidth: 240)
                    }
                }
            }
            strip {
                Button(loc("Cevapla"), action: onOpen)
                    .buttonStyle(RowButtonStyle(tint: tint))
            }
        }
        .disabled(isBusy || isLocked)
    }

    private func strip(@ViewBuilder buttons: () -> some View) -> some View {
        HStack(spacing: 6) {
            // Sorudan hiç değilse bu kadarı okunmuyorsa düğmeler sığmamış sayılır.
            Group {
                if let problem {
                    Text(problem)
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .allowsHitTesting(false)
                } else {
                    RowText(text, isStrong: true)
                }
            }
            .frame(minWidth: 100, idealWidth: 100, maxWidth: .infinity)
            if isBusy { ProgressView().controlSize(.small) }
            buttons()
        }
    }
}
