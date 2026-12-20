//
//  BubbleDrag.swift
//  NotchPoint
//

import SwiftUI

/// Desk'i adından tutup ekranda bir yere sürükleme. Dosya sürüklemesi değil, panelin içinde kalan bir hareket:
/// dosya bırakma yerleriyle karışmaz, dışarı bırakılınca hiçbir şey olmaz.
@Observable
final class BubbleDrag {
    static let space = "files"

    private(set) var deskID: UUID?
    private(set) var location: CGPoint = .zero
    /// Desk'lerin durduğu alan (`space` düzleminde).
    @ObservationIgnored var deskArea: CGRect = .zero
    /// Ekrandaki desk'lerin başlığındaki çöp kutuları.
    @ObservationIgnored var trashAreas: [UUID: CGRect] = [:]
    /// "Sil?" diye sorulan desk ve sorunun durduğu çöp.
    var deletion: DeskDeletion?

    func move(_ deskID: UUID, to location: CGPoint) {
        self.deskID = deskID
        self.location = location
    }

    func end() {
        deskID = nil
    }

    /// İmlecin olduğu yere bırakılırsa ne olur.
    func drop(in panes: DeskPanes) -> DeskDrop? {
        guard let deskID, trashPane(in: panes) == nil else { return nil }
        return panes.drop(of: deskID, at: location, in: deskArea)
    }

    /// Sürüklenen desk bir çöpün üstündeyse o çöpün bulunduğu desk.
    func trashPane(in panes: DeskPanes) -> UUID? {
        guard deskID != nil else { return nil }
        // Küçük hedef: biraz pay.
        return panes.shown.first { trashAreas[$0]?.insetBy(dx: -6, dy: -6).contains(location) == true }
    }

    /// Boş desk hemen silinir, dolu olan için sorulur.
    func askToDelete(_ deskID: UUID, in paneID: UUID, store: DeskStore) {
        withAnimation(.snappy) {
            if store.desk(deskID)?.entries.isEmpty == true {
                store.deleteDesk(deskID)
            } else {
                deletion = DeskDeletion(deskID: deskID, paneID: paneID)
            }
        }
    }
}

nonisolated struct DeskDeletion: Equatable, Sendable {
    let deskID: UUID
    let paneID: UUID
}

/// Sürüklenirken imlecin altında taşınan desk adı.
struct BubbleDragGhost: View {
    @Environment(FilesBrowser.self) private var browser
    let drag: BubbleDrag

    var body: some View {
        if let desk = browser.desks.desks.first(where: { $0.id == drag.deskID }) {
            HStack(spacing: 5) {
                DeskIcon(desk: desk)
                Text(desk.name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
                    .fixedSize()
            }
            .padding(.leading, 2)
            .padding(.trailing, 10)
            .frame(height: DeskBalls.height)
            .background(Capsule().fill(Color(white: 0.18)))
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
                    .fill(.white.opacity(0.1))
                    .strokeBorder(.white.opacity(0.5), lineWidth: 1.5)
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
