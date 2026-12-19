//
//  DeskBubbles.swift
//  NotchPoint
//

import SwiftUI

/// Başlıkta aramanın solundaki desk baloncukları ve "+" (en fazla 2 desk). Dosya baloncuğun üstüne
/// bırakılırsa desk açılmadan içine eklenir.
/// Oluştururken isim kutusu açılır; Enter varsayılan ismi ("Desk 1") onaylar.
struct DeskBubbles: View {
    @Environment(FilesBrowser.self) private var browser
    let drag: BubbleDrag

    @State private var renamingID: UUID?
    @State private var draftName = ""
    @FocusState private var isNameFieldFocused: Bool

    private static let size: CGFloat = 24

    var body: some View {
        HStack(spacing: 3) {
            ForEach(browser.desks.desks) { desk in
                if renamingID == desk.id {
                    nameField(for: desk)
                } else {
                    DeskBubble(desk: desk, drag: drag, size: Self.size)
                        .contextMenu {
                            OpenOnSideButtons(source: .desk(desk.id))
                            Divider()
                            Button(loc("Yeniden Adlandır")) { startRenaming(desk) }
                            Button(loc("Desk'i Sil"), role: .destructive) {
                                withAnimation(.snappy) { browser.deleteDesk(desk.id) }
                            }
                        }
                }
            }

            if browser.desks.canCreateDesk {
                FilterBubble(title: loc("Yeni desk oluştur"), tint: .gray, isActive: false, size: Self.size, action: createDesk) {
                    FilterBubbleSymbol(symbol: "plus", tint: Color(white: 0.8), isActive: false, size: Self.size)
                }
            }
        }
    }

    private func nameField(for desk: Desk) -> some View {
        TextField(loc("Desk adı"), text: $draftName)
            .textFieldStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8)
            .frame(width: 96, height: 20)
            .background(Capsule().fill(.white.opacity(0.16)))
            .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.7)))
            .focused($isNameFieldFocused)
            .onSubmit { commitRename(desk.id) }
            .onKeyPress(.escape) {
                // Vazgeçilirse mevcut (varsayılan) isim kalır.
                renamingID = nil
                return .handled
            }
            .onChange(of: isNameFieldFocused) { _, focused in
                if !focused, renamingID == desk.id { commitRename(desk.id) }
            }
            .onAppear { isNameFieldFocused = true }
    }

    // MARK: - Eylemler

    private func createDesk() {
        guard let desk = browser.createDesk() else { return }
        startRenaming(desk)
    }

    private func startRenaming(_ desk: Desk) {
        draftName = desk.name
        renamingID = desk.id
    }

    private func commitRename(_ deskID: UUID) {
        browser.desks.rename(deskID, to: draftName)
        renamingID = nil
    }
}

/// Üstüne dosya bırakılabilen desk baloncuğu.
private struct DeskBubble: View {
    @Environment(FilesBrowser.self) private var browser
    let desk: Desk
    let drag: BubbleDrag
    let size: CGFloat

    @State private var isDropTargeted = false

    var body: some View {
        FilesBubble(source: .desk(desk.id), drag: drag, size: size)
            .scaleEffect(isDropTargeted ? 1.25 : 1)
            .animation(.snappy(duration: 0.15), value: isDropTargeted)
            .dropDestination(for: DeskDropItem.self) { items, _ in
                DeskDrag.handleDrop(items, into: desk.id, store: browser.desks)
                return !items.isEmpty
            } isTargeted: { isDropTargeted = $0 }
    }
}
