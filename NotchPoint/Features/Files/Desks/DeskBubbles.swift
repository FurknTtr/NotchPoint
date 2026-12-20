//
//  DeskBubbles.swift
//  NotchPoint
//

import SwiftUI

/// Desk alanının üstündeki baloncuklar ve "+".
/// Oluştururken isim kutusu açılır; Enter varsayılan ismi ("Desk 1") onaylar.
struct DeskBubbles: View {
    @Environment(FilesBrowser.self) private var browser
    let drag: BubbleDrag
    /// Adı yazılan desk. Sekme de bilir: kutuya yazılan harfleri aramaya götürmesin.
    @Binding var renamingID: UUID?
    @State private var draftName = ""
    @FocusState private var isNameFieldFocused: Bool

    private var store: DeskStore { browser.desks }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(store.desks) { desk in
                if renamingID == desk.id {
                    nameField(for: desk)
                } else {
                    DeskBubble(desk: desk, drag: drag)
                        .contextMenu { menu(for: desk) }
                }
            }

            if store.canCreateDesk {
                FilterBubble(title: loc("Yeni desk oluştur"), tint: .gray, isActive: false, size: DeskBubbleFace.size, action: createDesk) {
                    FilterBubbleSymbol(symbol: "plus", tint: Color(white: 0.8), isActive: false, size: DeskBubbleFace.size)
                }
            }
        }
    }

    @ViewBuilder
    private func menu(for desk: Desk) -> some View {
        // Sürüklemeyi bilmeyen için aynı iş.
        Button(loc("Sola Aç"), systemImage: "rectangle.lefthalf.filled") {
            open(desk, at: .left)
        }
        .disabled(store.panes.isAtEdge(desk.id, .left))
        Button(loc("Sağa Aç"), systemImage: "rectangle.righthalf.filled") {
            open(desk, at: .right)
        }
        .disabled(store.panes.isAtEdge(desk.id, .right))
        Divider()
        Button(loc("Yeniden Adlandır")) { startRenaming(desk) }
        Button(loc("Desk'i Sil"), role: .destructive) {
            withAnimation(.snappy) { store.deleteDesk(desk.id) }
        }
    }

    private func nameField(for desk: Desk) -> some View {
        TextField(loc("Desk adı"), text: $draftName)
            .textFieldStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8)
            .frame(width: 96, height: 22)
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

    private func open(_ desk: Desk, at edge: DeskPanes.Edge) {
        withAnimation(.snappy) {
            store.arrange { $0.open(desk.id, at: edge) }
        }
    }

    private func createDesk() {
        guard let desk = store.createDesk() else { return }
        startRenaming(desk)
    }

    private func startRenaming(_ desk: Desk) {
        draftName = desk.name
        renamingID = desk.id
    }

    private func commitRename(_ deskID: UUID) {
        store.rename(deskID, to: draftName)
        renamingID = nil
    }
}

/// Desk baloncuğu: tıklayınca büyük açılır, sürüklenince bırakıldığı sütuna oturur. Üstüne dosya bırakılınca
/// desk açılmadan içine eklenir.
private struct DeskBubble: View {
    @Environment(FilesBrowser.self) private var browser
    let desk: Desk
    let drag: BubbleDrag

    @State private var isDropTargeted = false

    var body: some View {
        let isActive = browser.desks.panes.shown.contains(desk.id)

        DeskBubbleFace(desk: desk, isActive: isActive)
            .opacity(drag.deskID == desk.id ? 0.4 : 1)
            .scaleEffect(isDropTargeted ? 1.25 : 1)
            .animation(.snappy(duration: 0.15), value: isDropTargeted)
            .quickHint(desk.name, isEnabled: drag.deskID == nil, alignment: .trailing)
            .onTapGesture {
                withAnimation(.snappy) { browser.desks.arrange { $0.open(desk.id) } }
            }
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named(BubbleDrag.space))
                    .onChanged { drag.move(desk.id, to: $0.location) }
                    .onEnded { _ in
                        let drop = drag.drop(in: browser.desks.panes)
                        drag.end()
                        guard let drop else { return }
                        withAnimation(.snappy) { browser.desks.arrange { $0.apply(drop, desk.id) } }
                    }
            )
            .dropDestination(for: DeskDropItem.self) { items, _ in
                DeskDrag.handleDrop(items, into: desk.id, store: browser.desks)
                return !items.isEmpty
            } isTargeted: { isDropTargeted = $0 }
            .accessibilityLabel(desk.name)
            .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }
}

/// Baloncuğun görünüşü; köşesinde desk'leri birbirinden ayıran yazı: "Desk 2" → 2, "Okul" → O.
struct DeskBubbleFace: View {
    static let size: CGFloat = 28
    let desk: Desk
    let isActive: Bool

    var body: some View {
        BubbleFace(tint: .orange, isActive: isActive, size: Self.size) {
            FilterBubbleSymbol(symbol: "tray.full.fill", tint: .orange, isActive: isActive, size: Self.size)
        }
        .overlay(alignment: .bottomTrailing) {
            if let badge = Self.badge(for: desk.name) {
                Text(badge)
                    .font(.system(size: 8, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 11, height: 11)
                    .background(Circle().fill(.black))
            }
        }
    }

    static func badge(for name: String) -> String? {
        if name.hasPrefix("Desk "), let number = Int(name.dropFirst(5)) { return "\(number)" }
        return name.first.map { String($0).uppercased(with: AppLanguage.current.locale) }
    }
}
