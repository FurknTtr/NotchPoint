//
//  BubbleDrag.swift
//  NotchPoint
//

import SwiftUI

/// Baloncuğun sağ veya sol yarıya sürüklenmesi. Dosya sürüklemesi değil, panelin içinde kalan bir hareket:
/// dosya bırakma yerleriyle karışmaz, dışarı bırakılınca hiçbir şey olmaz.
@Observable
final class BubbleDrag {
    static let space = "files"

    private(set) var source: FilesSource?
    private(set) var location: CGPoint = .zero
    /// Sayfaların durduğu alan (`space` düzleminde).
    @ObservationIgnored var area: CGRect = .zero

    /// İmlecin üstünde durduğu yarı.
    var side: PaneSide? {
        source == nil ? nil : PaneSide.at(location, in: area)
    }

    func move(_ source: FilesSource, to location: CGPoint) {
        self.source = source
        self.location = location
    }

    /// Bırakılan yarıyı döner.
    func end() -> PaneSide? {
        defer { source = nil }
        return side
    }
}

/// Sürüklenirken imlecin altında taşınan baloncuk.
struct BubbleDragGhost: View {
    @Environment(FilesBrowser.self) private var browser
    let drag: BubbleDrag

    var body: some View {
        if let source = drag.source {
            let look = BubbleLook(source, desks: browser.desks)
            BubbleFace(tint: look.tint, isActive: true) { look.icon() }
                .shadow(color: .black.opacity(0.5), radius: 5, y: 2)
                .position(drag.location)
                .allowsHitTesting(false)
        }
    }
}

/// Bırakınca dolacak yarıyı gösterir.
struct PaneDropHint: View {
    @Environment(FilesBrowser.self) private var browser
    let drag: BubbleDrag

    var body: some View {
        if let source = drag.source, let side = drag.side, browser.panes.accepts(source, on: side) {
            HStack(spacing: 8) {
                half(isLit: side == .left)
                half(isLit: side == .right)
            }
            .allowsHitTesting(false)
            .animation(.easeOut(duration: 0.12), value: side)
        }
    }

    private func half(isLit: Bool) -> some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(Color.accentColor.opacity(0.28))
            .strokeBorder(Color.accentColor, lineWidth: 1.5)
            .opacity(isLit ? 1 : 0)
    }
}
