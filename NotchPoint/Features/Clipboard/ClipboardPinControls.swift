//
//  ClipboardPinControls.swift
//  NotchPoint
//

import SwiftUI

/// Pano kartının sağ üstü: iğnelide isim etiketi ve iğne. İğnesizde iğne sadece kartın üzerine gelince belirir.
struct ClipboardPinControls: View {
    let item: ClipboardItem
    let isCardHovered: Bool
    let onName: () -> Void
    let onPin: () -> Void

    private static let pinTint = Color.orange
    /// İsim ve dolu etiket.
    static let nameColor = Color.white.opacity(0.85)

    static var pinMark: some View {
        Image(systemName: "pin.fill")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(pinTint)
    }

    var body: some View {
        HStack(spacing: 0) {
            if item.isPinned {
                Button(action: onName) {
                    TagIcon(isFilled: item.name != nil)
                        .foregroundStyle(item.name == nil ? .white.opacity(0.35) : Self.nameColor)
                        .frame(width: 18, height: 14)
                        .contentShape(Rectangle())
                }
                .help(item.name == nil ? loc("İsim ver") : loc("İsmi değiştir"))
            }
            Button(action: onPin) {
                Image(systemName: item.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(item.isPinned ? Self.pinTint : .white.opacity(0.45))
                    .frame(width: 16, height: 14)
                    // Tıklama alanı simgeden büyük, yerleşim aynı (bkz. kartın göz düğmesi). Solda isim etiketi var.
                    .padding(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 6))
                    .contentShape(Rectangle())
            }
            .padding(EdgeInsets(top: -6, leading: 0, bottom: -6, trailing: -6))
            .help(item.isPinned ? loc("İğneyi kaldır") : loc("İğnele"))
            .opacity(item.isPinned || isCardHovered ? 1 : 0)
        }
        .buttonStyle(.plain)
    }
}

/// İğneli kartın isim kutusu. Yazdıkça kaydedilir (panel kapanırsa kaybolmaz); boş bırakılırsa isim kalkar.
/// Esc'yi `ClipboardTab` yakalar: tuşlar kutudan önce sekmeye geliyor.
struct ClipboardNameField: View {
    let item: ClipboardItem
    let onFinish: () -> Void

    @FocusState private var isFocused: Bool

    private var name: Binding<String> {
        Binding(get: { item.name ?? "" }, set: { ClipboardStore.shared.setName($0, of: item.id) })
    }

    var body: some View {
        TextField(loc("İsim ver"), text: name)
            .textFieldStyle(.plain)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(ClipboardPinControls.nameColor)
            .padding(.horizontal, 6)
            .frame(height: 14)
            .background(Capsule().fill(.white.opacity(0.12)))
            .focused($isFocused)
            .onSubmit(onFinish)
            .onChange(of: isFocused) { _, focused in
                if !focused { onFinish() }
            }
            .onAppear { isFocused = true }
    }
}
