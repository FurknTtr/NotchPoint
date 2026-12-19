//
//  FilesBubble.swift
//  NotchPoint
//

import SwiftUI

/// Bir sayfanın baloncuktaki adı, simgesi ve rengi.
struct BubbleLook {
    let title: String
    let symbol: String
    let tint: Color
    /// Desk'leri birbirinden ayıran köşe yazısı: "Desk 2" → 2, "Okul" → O.
    var badge: String? = nil

    init(_ source: FilesSource, desks: DeskStore) {
        switch source {
        case .folder: (title, symbol, tint) = (loc("Klasörler"), "folder.fill", .blue)
        case .recent: (title, symbol, tint) = (loc("Son açılanlar"), "clock", .purple)
        case .downloads: (title, symbol, tint) = (loc("İndirilenler"), "arrow.down", .green)
        case .desk(let id):
            let name = desks.desks.first { $0.id == id }?.name ?? ""
            (title, symbol, tint) = (name, "tray.full.fill", .orange)
            badge = Self.badge(for: name)
        }
    }

    static func badge(for name: String) -> String? {
        if name.hasPrefix("Desk "), let number = Int(name.dropFirst(5)) { return "\(number)" }
        return name.first.map { String($0).uppercased(with: AppLanguage.current.locale) }
    }

    func icon(isActive: Bool = true, size: CGFloat = 30) -> some View {
        FilterBubbleSymbol(symbol: symbol, tint: tint, isActive: isActive, size: size)
    }
}

/// Sayfa baloncuğu: tıklayınca bütün sayfa onunla açılır, bir yarıya sürüklenince oraya oturur.
struct FilesBubble: View {
    @Environment(FilesBrowser.self) private var browser

    let source: FilesSource
    let drag: BubbleDrag
    var size: CGFloat = 30

    var body: some View {
        let look = BubbleLook(source, desks: browser.desks)
        let isActive = browser.panes.sources.contains(source)

        BubbleFace(tint: look.tint, isActive: isActive, size: size) {
            look.icon(isActive: isActive, size: size)
        }
        .overlay(alignment: .bottomTrailing) {
            if let badge = look.badge {
                Text(badge)
                    .font(.system(size: 8, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 11, height: 11)
                    .background(Circle().fill(.black))
            }
        }
        .opacity(drag.source == source ? 0.4 : 1)
        .help(look.title)
        .onTapGesture {
            withAnimation(.snappy) { browser.open(source) }
        }
        .gesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .named(BubbleDrag.space))
                .onChanged { drag.move(source, to: $0.location) }
                .onEnded { _ in
                    guard let side = drag.end() else { return }
                    withAnimation(.snappy) { browser.open(source, on: side) }
                }
        )
        .accessibilityLabel(look.title)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }
}

/// Sağ tık: sürüklemeyi bilmeyen için aynı iş.
struct OpenOnSideButtons: View {
    @Environment(FilesBrowser.self) private var browser
    let source: FilesSource

    var body: some View {
        Button(loc("Sola Aç"), systemImage: "rectangle.lefthalf.filled") { open(on: .left) }
            .disabled(!browser.panes.accepts(source, on: .left))
        Button(loc("Sağa Aç"), systemImage: "rectangle.righthalf.filled") { open(on: .right) }
            .disabled(!browser.panes.accepts(source, on: .right))
    }

    private func open(on side: PaneSide) {
        withAnimation(.snappy) { browser.open(source, on: side) }
    }
}
