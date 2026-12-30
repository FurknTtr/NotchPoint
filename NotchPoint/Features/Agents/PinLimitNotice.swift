//
//  PinLimitNotice.swift
//  NotchPoint
//

import SwiftUI

/// İğneler doluyken yeni bir kart iğnelenmek istenince, o kartın içinde: hangi kartın iğnesinin kalkacağını söyler.
/// "Bir daha gösterme" işaretlenip iğnelenirse bundan sonra sormadan yapılır.
struct PinLimitNotice: View {
    /// İğnesi kalkacak kart.
    let replaced: AgentThread
    let onCancel: () -> Void
    let onPin: () -> Void

    @State private var dontShowAgain = false

    private var replacedName: String {
        if !replaced.name.isEmpty || replaced.title != nil { return replaced.displayName }
        guard let message = replaced.userMessage else { return replaced.agent.name }
        return replaced.agent.name + " · " + message.prefix(40).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(loc("En fazla \(AgentInbox.maxPins) kart iğnelenir. Bunu iğnelersen en alttakinin iğnesi kalkar:"))
                .foregroundStyle(.white.opacity(0.75))
            Text(verbatim: replacedName)
                .fontWeight(.semibold)
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
            HStack(spacing: 8) {
                Toggle(loc("Bir daha gösterme"), isOn: $dontShowAgain)
                    .toggleStyle(.checkbox)
                    .foregroundStyle(.white.opacity(0.6))
                Spacer(minLength: 8)
                Button(loc("Vazgeç"), action: onCancel)
                    .buttonStyle(.bordered)
                Button(loc("İğnele")) {
                    if dontShowAgain { AppSettings.shared.skipsPinLimitNotice = true }
                    onPin()
                }
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.small)
        }
        .font(.system(size: 11))
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(.orange.opacity(0.1)))
    }
}
