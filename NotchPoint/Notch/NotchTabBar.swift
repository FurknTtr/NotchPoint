//
//  NotchTabBar.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Çentiğin iki yanına dağılan sekme çubuğu.
///
/// - En fazla 4 sekmede hepsi ikon + isim gösterilir.
/// - 5–6 sekmede sadece ikon gösterilir; seçili sekmenin ismi yaylı animasyonla açılır.
/// - 6'dan fazlası sağ gruptaki "…" menüsüne taşınır.
/// - Ayarlar butonu ayrıdır (`NotchSettingsButton`), şeklin köşesinde durur.
struct NotchTabBar: View {
    @Binding var selection: NotchTab
    let tabs: [NotchTab]
    let notchWidth: CGFloat

    /// Çubuğun sabit genişliği: en dar panele (Orta/Müzik) sığar, boyut değişince değişmez.
    /// Eskiden içerikle birlikte genişlerdi: şekil + içerik kenar boşlukları (2 × 22) çıkınca 640 − 16.
    static let width = PanelSize.medium.dimensions.width - 16

    private let maxLabeledTabs = 4
    private let maxVisibleTabs = 6
    private let notchGapPadding: CGFloat = 8
    private let cornerButtonSize: CGFloat = 24
    /// Panel boyut animasyonuyla aynı olmalı; farklı olunca geçişte çubuk sallanıyordu.
    private let selectionAnimation = NotchViewModel.tabAnimation

    var body: some View {
        let visible = Array(tabs.prefix(maxVisibleTabs))
        let overflow = Array(tabs.dropFirst(maxVisibleTabs))
        // Tek sayıda sekmede fazlası sola düşer.
        let leftCount = (visible.count + 1) / 2
        let showsAllLabels = tabs.count <= maxLabeledTabs
        // Ayarlar butonu için iki yanda eşit pay bırak ki boşluk tam çentiğin altında kalsın.
        let edgeReserve = cornerButtonSize + 4

        HStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(visible.prefix(leftCount)) { tab in
                    tabButton(tab, showsAllLabels: showsAllLabels)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)

            Color.clear
                .frame(width: notchWidth + notchGapPadding * 2)

            HStack(spacing: 4) {
                ForEach(visible.dropFirst(leftCount)) { tab in
                    tabButton(tab, showsAllLabels: showsAllLabels)
                }
                if !overflow.isEmpty {
                    overflowMenu(overflow)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, edgeReserve)
        .animation(selectionAnimation, value: selection)
    }

    // MARK: - Parçalar

    private func tabButton(_ tab: NotchTab, showsAllLabels: Bool) -> some View {
        let isSelected = selection == tab
        let showsLabel = showsAllLabels || isSelected

        return Button {
            selection = tab
        } label: {
            HStack(spacing: 5) {
                Image(systemName: tab.symbol)
                if showsLabel {
                    Text(tab.title)
                        .lineLimit(1)
                        .transition(.opacity.combined(with: .scale(scale: 0.5, anchor: .leading)))
                }
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, showsLabel ? 10 : 7)
            .padding(.vertical, 4)
            .foregroundStyle(isSelected ? .white : .white.opacity(0.55))
            .background(Capsule().fill(isSelected ? .white.opacity(0.15) : .clear))
            // Klavyeyle sekme çubuğundayken seçili sekmenin çerçevesi (← → ile gezilir).
            .overlay {
                if isSelected, NotchKeyboard.shared.isTabBarFocused {
                    Capsule().strokeBorder(.white.opacity(0.7), lineWidth: 1.5)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(tab.title)
    }

    private func overflowMenu(_ overflowTabs: [NotchTab]) -> some View {
        // Seçili sekme menüdeyse "…" butonu da seçili görünür.
        let containsSelection = overflowTabs.contains(selection)

        return Menu {
            ForEach(overflowTabs) { tab in
                Button {
                    selection = tab
                } label: {
                    Label(tab.title, systemImage: tab.symbol)
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: cornerButtonSize, height: cornerButtonSize)
                .foregroundStyle(containsSelection ? .white : .white.opacity(0.55))
                .background(Capsule().fill(containsSelection ? .white.opacity(0.15) : .clear))
                .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Diğer sekmeler")
    }
}

/// Açık panelin sağ üst köşesindeki Ayarlar butonu.
struct NotchSettingsButton: View {
    @Environment(\.openSettings) private var openSettings

    private let size: CGFloat = 24

    var body: some View {
        Button {
            // Ajan uygulama olduğumuz için pencere öne gelsin diye uygulamayı aktifleştir.
            NSApp.activate()
            openSettings()
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: size, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Ayarlar")
    }
}
