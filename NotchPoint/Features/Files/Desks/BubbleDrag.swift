//
//  BubbleDrag.swift
//  NotchPoint
//

import SwiftUI

/// Desk baloncuğunu ekranda bir yere sürükleme. Dosya sürüklemesi değil, panelin içinde kalan bir hareket:
/// dosya bırakma yerleriyle karışmaz, dışarı bırakılınca hiçbir şey olmaz.
@Observable
final class BubbleDrag {
    static let space = "files"

    private(set) var deskID: UUID?
    private(set) var location: CGPoint = .zero
    /// Desk'lerin durduğu alan (`space` düzleminde).
    @ObservationIgnored var deskArea: CGRect = .zero

    func move(_ deskID: UUID, to location: CGPoint) {
        self.deskID = deskID
        self.location = location
    }

    func end() {
        deskID = nil
    }

    /// İmlecin olduğu yere bırakılırsa ne olur.
    func drop(in panes: DeskPanes) -> DeskDrop? {
        guard let deskID else { return nil }
        return panes.drop(of: deskID, at: location, in: deskArea)
    }
}

/// Sürüklenirken imlecin altında taşınan baloncuk.
struct BubbleDragGhost: View {
    @Environment(FilesBrowser.self) private var browser
    let drag: BubbleDrag

    var body: some View {
        if let desk = browser.desks.desks.first(where: { $0.id == drag.deskID }) {
            DeskBubbleFace(desk: desk, isActive: true)
                .shadow(color: .black.opacity(0.5), radius: 5, y: 2)
                .position(drag.location)
                .allowsHitTesting(false)
        }
    }
}

/// Bırakınca desk'in oturacağı yeri gösterir.
struct DeskDropHint: View {
    @Environment(FilesBrowser.self) private var browser
    let drag: BubbleDrag

    var body: some View {
        let drop = drag.drop(in: browser.desks.panes)
        ZStack {
            if let drop {
                let frame = frame(of: drop)
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.accentColor.opacity(0.28))
                    .strokeBorder(Color.accentColor, lineWidth: 1.5)
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.12), value: drop)
    }

    private func frame(of drop: DeskDrop) -> CGRect {
        switch drop {
        case .insert(let column, let columns), .place(let column, let columns):
            let area = drag.deskArea
            let width = DeskArea.paneWidth(in: area.width, count: columns)
            return CGRect(x: area.minX + CGFloat(column) * (width + DeskArea.spacing), y: area.minY, width: width, height: area.height)
        }
    }
}
