//
//  ClipboardFilter.swift
//  NotchPoint
//

import SwiftUI

/// Panoda hangi kartların görüneceği: tür (görsel, metin, bağlantı) ve iğne, ikisi birlikte de seçilebilir (iğneli
/// görseller gibi). Bağlantılar metin de sayılır, Metinler'de de görünür. Hatırlanmaz:
/// paneli açınca yeni kopyalanan hep görünsün.
struct ClipboardFilter: Equatable {
    enum Kind { case image, text, link }

    var kind: Kind?
    var pinnedOnly = false

    var isActive: Bool { kind != nil || pinnedOnly }

    /// İğneliler görünümünde sıra iğnelenme sırası (yeni iğnelenen sonda): yeni kopyalar kartların yerini oynatmaz.
    func apply(to items: [ClipboardItem]) -> [ClipboardItem] {
        let shown = items.filter { item in
            matches(item) && (!pinnedOnly || item.isPinned)
        }
        guard pinnedOnly else { return shown }
        return shown.sorted { ($0.pinnedAt ?? .distantPast) < ($1.pinnedAt ?? .distantPast) }
    }

    private func matches(_ item: ClipboardItem) -> Bool {
        switch kind {
        case nil: true
        case .image: item.kind == .image
        case .text: item.kind != .image
        case .link: item.isLink
        }
    }
}

/// Başlıktaki filtre baloncukları. Seçiliye yeniden basınca filtre kalkar.
struct ClipboardFilterBar: View {
    @Binding var filter: ClipboardFilter

    private static let size: CGFloat = 24

    var body: some View {
        HStack(spacing: 2) {
            bubble("photo.fill", .teal, loc("Görseller"), isActive: filter.kind == .image) {
                filter.kind = filter.kind == .image ? nil : .image
            }
            bubble("textformat", Color(white: 0.8), loc("Metinler"), isActive: filter.kind == .text) {
                filter.kind = filter.kind == .text ? nil : .text
            }
            bubble("link", .softBlue, loc("Bağlantılar"), isActive: filter.kind == .link) {
                filter.kind = filter.kind == .link ? nil : .link
            }
            bubble("pin.fill", .orange, loc("İğneliler"), isActive: filter.pinnedOnly) {
                filter.pinnedOnly.toggle()
            }
        }
    }

    private func bubble(_ symbol: String, _ tint: Color, _ title: String, isActive: Bool,
                        action: @escaping () -> Void) -> some View {
        FilterBubble(title: title, tint: tint, isActive: isActive, size: Self.size, action: action) {
            FilterBubbleSymbol(symbol: symbol, tint: tint, isActive: isActive, size: Self.size)
        }
    }
}
