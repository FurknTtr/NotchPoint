//
//  ThreadMenu.swift
//  NotchPoint
//

import SwiftUI

/// Adın yanındaki ⋯.
struct MenuGlyph: View {
    let thread: AgentThread
    @Environment(CardBoard.self) private var board

    var body: some View {
        RowGlyphButton(symbol: "ellipsis", title: loc("Seçenekler")) {
            withAnimation(.snappy) { board.openMenu = thread.id }
        }
    }
}

/// ⋯ basılınca satırın yerine geçen yazılı düğmeler ve kapatma.
struct ThreadMenu: View {
    let thread: AgentThread
    var isTight = false
    @Environment(CardBoard.self) private var board

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: isTight ? 3 : 8) { ThreadMenuButtons(thread: thread, isTight: isTight) }
            Spacer(minLength: 0)
            RowGlyphButton(symbol: "xmark", title: loc("Kapat"), size: 10) {
                withAnimation(.snappy) { board.openMenu = nil }
            }
        }
    }
}

/// Düğmelerin kendisi; satırda yan yana, sol kartta alt alta dizilir.
struct ThreadMenuButtons: View {
    let thread: AgentThread
    var isTight = false
    @Environment(CardBoard.self) private var board

    private var inbox: AgentInbox { .shared }

    var body: some View {
        Group {
            Button(loc("Aç")) { close { inbox.open(thread) } }
            Button(loc("İsim")) { close { board.naming = thread.id } }
            Button(thread.isPinned ? loc("İğneyi al") : loc("İğnele")) { close(togglePin) }
            if inbox.lead(of: thread) != nil {
                Button(loc("Ayır")) { close { inbox.detach(thread.id) } }
            } else {
                linkMenu
            }
            if thread.canStop {
                Button(loc("Durdur")) { close { inbox.stop(thread) } }
                    .disabled(thread.isStopping)
            }
            Button(loc("Kaldır")) { close { inbox.dismissThread(thread.id) } }
        }
        .buttonStyle(RowButtonStyle(isTight: isTight))
    }

    /// Kime bağlanacağı sorulur.
    private var linkMenu: some View {
        let targets = inbox.linkTargets(for: thread)
        return Menu(loc("Bağla")) {
            ForEach(targets) { target in
                Button(target.displayName) { close { inbox.link(thread.id, to: target.id) } }
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(targets.isEmpty)
    }

    private func close(_ action: () -> Void) {
        withAnimation(.snappy) {
            board.openMenu = nil
            action()
        }
    }

    private func togglePin() {
        if !thread.isPinned, inbox.pinToReplace != nil, !AppSettings.shared.skipsPinLimitNotice {
            board.asksPin = thread.id
        } else {
            board.asksPin = nil
            inbox.togglePin(thread.id)
        }
    }
}

/// İğneli sohbetin adının önündeki işaret.
struct PinMark: View {
    var body: some View {
        Image(systemName: "pin.fill")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.white.opacity(0.6))
            .allowsHitTesting(false)
    }
}

/// İğneler doluyken: hangisinin kalkacağını soran uyarı, iğnelenmek istenen `threads` içindeyse görünür.
struct PinLimitAsk: View {
    let threads: [AgentThread]
    @Environment(CardBoard.self) private var board

    var body: some View {
        if let thread = threads.first(where: { $0.id == board.asksPin }), !thread.isPinned,
           let replaced = AgentInbox.shared.pinToReplace {
            PinLimitNotice(replaced: replaced) {
                withAnimation(.snappy) { board.asksPin = nil }
            } onPin: {
                withAnimation(.snappy) {
                    board.asksPin = nil
                    AgentInbox.shared.togglePin(thread.id)
                }
            }
        }
    }
}
