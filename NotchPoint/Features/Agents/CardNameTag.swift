//
//  CardNameTag.swift
//  NotchPoint
//

import SwiftUI

/// İğnenin solundaki etiket: basınca sohbete isim verilir, isim etiketin solunda yazar. Yazdıkça modele gider (panel
/// kapanırsa kaybolmaz); boş bırakılırsa isim kalkar.
struct CardNameTag: View {
    let thread: AgentThread

    @State private var isEditing = false
    /// Esc ile vazgeçince dönülecek isim.
    @State private var oldName = ""
    @FocusState private var isFocused: Bool

    private var name: Binding<String> {
        Binding(get: { thread.name }, set: { AgentInbox.shared.setName(thread.id, $0) })
    }

    var body: some View {
        HStack(spacing: 4) {
            if isEditing {
                nameField
            }
            Button(action: isEditing ? finish : start) {
                HStack(spacing: 4) {
                    if !isEditing, !thread.name.isEmpty {
                        Text(verbatim: thread.name)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1)
                    }
                    Image(systemName: thread.name.isEmpty ? "tag" : "tag.fill")
                        .font(.system(size: 10, weight: .semibold))
                        // Simge sağ üste bakıyor; sola çevrilir.
                        .rotationEffect(.degrees(-135))
                        .foregroundStyle(thread.name.isEmpty ? .white.opacity(0.35) : thread.agent.glowColor)
                        .frame(width: 20, height: 16)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(thread.name.isEmpty ? loc("İsim ver") : loc("İsmi değiştir"))
        }
    }

    private var nameField: some View {
        TextField(loc("İsim ver"), text: name)
            .textFieldStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 8)
            .frame(width: 140, height: 18)
            .background(Capsule().fill(.white.opacity(0.12)))
            .overlay(Capsule().strokeBorder(thread.agent.glowColor.opacity(0.6)))
            .focused($isFocused)
            .onSubmit(finish)
            .onKeyPress(.escape) {
                name.wrappedValue = oldName
                isEditing = false
                return .handled
            }
            .onChange(of: isFocused) { _, focused in
                if !focused, isEditing { finish() }
            }
            .onAppear { isFocused = true }
    }

    private func start() {
        oldName = thread.name
        isEditing = true
    }

    private func finish() {
        name.wrappedValue = thread.name.trimmingCharacters(in: .whitespacesAndNewlines)
        isEditing = false
    }
}
