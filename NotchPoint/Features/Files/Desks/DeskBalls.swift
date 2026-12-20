//
//  DeskBalls.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Üst satırın sağı: her Desk için renkli bir top ve "+". Adı imleç gelince topun solunda açılır, soldaki toplar kayar,
/// kendi topu yuvasında kalır (`DeskBallLayout`). Açık Desk'in adı zaten aşağıda yazdığı için onunki açılmaz.
struct DeskBalls: View {
    static let height: CGFloat = 26

    @Environment(FilesBrowser.self) private var browser
    let drag: BubbleDrag
    /// Adı değiştirilecek desk; kutu desk'in başlığında açılır.
    @Binding var renamingID: UUID?

    /// Adı açık olan top.
    @State private var hoveredID: UUID?
    /// İmlecin altındaki top; kısa beklemeden sonra `hoveredID` olur.
    @State private var targetID: UUID?
    @State private var hoverTask: Task<Void, Never>?
    @State private var width: CGFloat = 0

    private var store: DeskStore { browser.desks }

    var body: some View {
        let layout = layout

        ZStack(alignment: .topTrailing) {
            Color.clear

            ForEach(Array(store.desks.enumerated()), id: \.element.id) { index, desk in
                DeskBall(desk: desk, drag: drag, showsName: layout.open?.index == index)
                    .contextMenu { menu(for: desk) }
                    .frame(width: layout.width(index))
                    .offset(x: -layout.trailing(index))
            }

            if store.canCreateDesk {
                Button { withAnimation(.snappy) { createDesk() } } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(.white.opacity(0.1)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(loc("Yeni Desk oluştur"))
                .frame(width: DeskBallLayout.pitch, height: Self.height)
            }
        }
        .frame(height: Self.height)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): hover(layout.slot(at: point.x, rowWidth: width))
            case .ended: hover(nil)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    // MARK: - Yerleşim

    private var layout: DeskBallLayout {
        var layout = DeskBallLayout(count: store.desks.count, hasPlus: store.canCreateDesk)
        if let index = store.desks.firstIndex(where: { $0.id == hoveredID }), !store.panes.shown.contains(store.desks[index].id) {
            layout.open = (index, DeskBall.nameWidth(store.desks[index].name))
        }
        return layout
    }

    private func hover(_ index: Int?) {
        // Top sürüklenirken yerler oynamasın.
        let id = drag.deskID == nil ? index.map { store.desks[$0].id } : nil
        guard id != targetID else { return }
        targetID = id
        // Adı açıkken yana geçiş hemen olur. İlk açılışta kısa bekleme: imleç üstünden geçip giderken açılmasın.
        let delay = id == nil ? 100 : hoveredID == nil ? 60 : 0
        hoverTask?.cancel()
        hoverTask = Task {
            if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
            guard !Task.isCancelled else { return }
            withAnimation(.snappy(duration: 0.2)) { hoveredID = id }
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
        Button(loc("Yeniden Adlandır")) {
            // Adı başlığında yazılıyor: kapalıysa önce açılır.
            if !store.panes.shown.contains(desk.id) { withAnimation(.snappy) { store.arrange { $0.open(desk.id) } } }
            renamingID = desk.id
        }
        Button(loc("Zip'le")) { Task { await store.archive(desk.id) } }
            .disabled(!store.canArchive(desk.id))
        Button(loc("Desk'i Sil"), role: .destructive) {
            withAnimation(.snappy) { store.deleteDesk(desk.id) }
        }
    }

    // MARK: - Eylemler

    private func open(_ desk: Desk, at edge: DeskPanes.Edge) {
        withAnimation(.snappy) {
            store.arrange { $0.open(desk.id, at: edge) }
        }
    }

    private func createDesk() {
        guard let desk = store.createDesk() else { return }
        renamingID = desk.id
    }
}

/// Desk adının yazıldığı kutu: ⏎ veya dışarı tıklama kaydeder, Esc eski adı bırakır.
struct DeskNameField: View {
    @Environment(FilesBrowser.self) private var browser
    let desk: Desk
    @Binding var renamingID: UUID?

    @State private var name = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(loc("Desk adı"), text: $name)
            .textFieldStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8)
            .frame(width: 96, height: 20)
            .background(Capsule().fill(.white.opacity(0.16)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.35)))
            .focused($isFocused)
            .onSubmit(commit)
            .onKeyPress(.escape) {
                renamingID = nil
                return .handled
            }
            .onChange(of: isFocused) { _, focused in
                if !focused, renamingID == desk.id { commit() }
            }
            .onAppear {
                name = desk.name
                isFocused = true
            }
    }

    private func commit() {
        browser.desks.rename(desk.id, to: name)
        renamingID = nil
    }
}

/// Desk'in topu: tıklayınca altta açılır, sürüklenince bırakıldığı yarıya oturur (çöpe bırakılırsa silinir). Üstüne
/// dosya bırakılınca Desk açılmadan içine eklenir.
private struct DeskBall: View {
    @Environment(FilesBrowser.self) private var browser
    let desk: Desk
    let drag: BubbleDrag
    let showsName: Bool

    @State private var isDropTargeted = false
    @State private var wasDragged = false
    @GestureState private var isPressed = false

    private static let maxNameWidth: CGFloat = 130
    private static let nameFont = NSFont.systemFont(ofSize: 11, weight: .medium)

    /// Ad açılınca eklenen en: yazı ve solundaki boşluk.
    static func nameWidth(_ name: String) -> CGFloat {
        min(ceil((name as NSString).size(withAttributes: [.font: nameFont]).width) + 1, maxNameWidth) + 9
    }

    var body: some View {
        let isActive = browser.desks.panes.shown.contains(desk.id)

        ZStack(alignment: .trailing) {
            Capsule()
                .fill(.white.opacity(showsName ? 0.16 : 0))
                .padding(.horizontal, 2)
            DeskIcon(desk: desk)
                .opacity(isActive || showsName || isDropTargeted ? 1 : 0.65)
                .overlay { Circle().strokeBorder(.white.opacity(isActive ? 0.85 : 0), lineWidth: 1.5).padding(-3) }
                .scaleEffect(isDropTargeted ? 1.2 : 1)
                .padding(.trailing, 5)
        }
        .frame(height: DeskBalls.height)
        // Yazı topun enini etkilemesin, açılırken soldan kırpılarak belirsin.
        .overlay(alignment: .trailing) {
            if showsName {
                Text(desk.name)
                    .font(Font(Self.nameFont))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(width: Self.nameWidth(desk.name) - 9, alignment: .trailing)
                    .padding(.trailing, DeskBallLayout.pitch - 1)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .opacity(drag.deskID == desk.id ? 0.4 : 1)
        .animation(.snappy(duration: 0.15), value: isDropTargeted)
        .quickHint(desk.name, isEnabled: isDropTargeted, isForced: isDropTargeted, alignment: .trailing)
        // Tıklama da burada: ayrı bir `onTapGesture` iken uzun beklemeden sonraki ilk tıklama çoğu kez kaçıyordu.
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named(BubbleDrag.space))
                .updating($isPressed) { _, isPressed, _ in isPressed = true }
                .onChanged { value in
                    let distance = hypot(value.translation.width, value.translation.height)
                    if distance < 4, drag.deskID != desk.id { wasDragged = false } else { wasDragged = true }
                    if wasDragged { drag.move(desk.id, to: value.location) }
                }
                .onEnded { _ in
                    if wasDragged {
                        finishDrag()
                    } else {
                        withAnimation(.snappy(duration: 0.2)) { browser.desks.arrange { $0.open(desk.id) } }
                    }
                }
        )
        // Sistem hareketi yarıda keserse `onEnded` gelmiyor; top imleçte asılı kalmasın.
        .onChange(of: isPressed) { if !isPressed { finishDrag() } }
        .dropDestination(for: DeskDropItem.self) { items, _ in
            DeskDrag.handleDrop(items, into: desk.id, store: browser.desks)
            return !items.isEmpty
        } isTargeted: { isDropTargeted = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(desk.name)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { browser.desks.arrange { $0.open(desk.id) } }
    }

    /// Bırakıldığı yere göre açar ya da silmeyi sorar.
    private func finishDrag() {
        guard drag.deskID == desk.id else { return }
        let drop = drag.drop(in: browser.desks.panes)
        let trash = drag.trashPane(in: browser.desks.panes)
        drag.end()
        if let trash {
            drag.askToDelete(desk.id, in: trash, store: browser.desks)
        } else if let drop {
            withAnimation(.snappy) { browser.desks.arrange { $0.apply(drop, desk.id) } }
        }
    }
}

/// Desk'in yuvarlağı: kendi renginde, içinde tepsi. Simgesizken ne olduğu belli olmuyor, renk seçici gibi duruyordu.
struct DeskIcon: View {
    let desk: Desk

    var body: some View {
        Image(systemName: "tray.full.fill")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(Circle().fill(desk.tint.color))
    }
}

/// Başlıkta adın yanındaki küçük nokta.
struct DeskDot: View {
    let desk: Desk

    var body: some View {
        Circle()
            .fill(desk.tint.color)
            .frame(width: 8, height: 8)
    }
}
