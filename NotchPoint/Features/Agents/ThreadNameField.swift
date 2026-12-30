//
//  ThreadNameField.swift
//  NotchPoint
//

import SwiftUI

/// Satırda adın yerine geçen yazı alanı. Yazdıkça modele gider (panel kapanırsa kaybolmaz); boş bırakılırsa sohbetin
/// kendi adına dönülür, Esc vazgeçer.
struct ThreadNameField: View {
    let thread: AgentThread
    let onDone: () -> Void

    /// Esc ile vazgeçince dönülecek isim.
    @State private var oldName = ""
    @FocusState private var isFocused: Bool

    private var name: Binding<String> {
        Binding(get: { thread.name }, set: { AgentInbox.shared.setName(thread.id, $0) })
    }

    var body: some View {
        TextField(thread.title ?? loc("İsim ver"), text: name)
            .textFieldStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(thread.agent.glowColor)
            .padding(.horizontal, 8)
            .frame(width: 140, height: 20)
            .background(Capsule().fill(.white.opacity(0.12)))
            .overlay(Capsule().strokeBorder(thread.agent.glowColor.opacity(0.6)))
            .focused($isFocused)
            .onSubmit(finish)
            .onKeyPress(.escape) {
                name.wrappedValue = oldName
                onDone()
                return .handled
            }
            .onChange(of: isFocused) { _, focused in
                if !focused { finish() }
            }
            .onAppear {
                oldName = thread.name
                isFocused = true
            }
    }

    private func finish() {
        name.wrappedValue = thread.name.trimmingCharacters(in: .whitespacesAndNewlines)
        onDone()
    }
}
