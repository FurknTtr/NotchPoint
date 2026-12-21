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
        // Müzik çalarken Müzik düğmesinin çevresinde çember: hareketli görünüm açıksa titreşir (seçiliyken beyaz),
        // kapalıysa seçili değilken kapak renginde sabit durur, seçiliyken her zamanki beyaz çerçeve kalır.
        let motion = AppSettings.shared.musicMotion
        let showsRing = tab == .music && NowPlaying.shared.isPlaying && (!isSelected || motion)

        return Button {
            selection = tab
        } label: {
            HStack(spacing: 5) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 19, height: 19)
                    .background(Circle().fill(circleColor(for: tab)))
                if showsLabel {
                    Text(tab.title)
                        .lineLimit(1)
                        .transition(.opacity.combined(with: .scale(scale: 0.5, anchor: .leading)))
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white.opacity(isSelected ? 1 : 0.85))
            .padding(.leading, 4)
            .padding(.trailing, showsLabel ? 10 : 4)
            .frame(height: 26)
            // Seçili: çevresi beyaz. Klavyeyle sekme çubuğundayken (← → ile gezilir) içi de dolar.
            .background {
                Capsule()
                    .fill(.white.opacity(isSelected ? (NotchKeyboard.shared.isTabBarFocused ? 0.3 : 0.08) : 0))
                    .strokeBorder(.white.opacity(isSelected && !showsRing ? 0.85 : 0), lineWidth: 1.5)
            }
            .contentShape(Capsule())
            .overlay {
                if showsRing {
                    MusicRhythmRing(tint: NowPlaying.shared.artworkTint, isWhite: isSelected, isAnimated: motion)
                        .padding(isSelected ? 0.75 - MusicRhythmRingView.wobbleRoom : -1 - MusicRhythmRingView.wobbleRoom)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
        }
        .buttonStyle(.plain)
        .help(tab.title)
    }

    /// Müzik çalarken Müzik düğmesinin dairesi kapağın rengini alır; renksiz kapakta ve çalmazken her zamanki sarı.
    private func circleColor(for tab: NotchTab) -> Color {
        guard tab == .music, NowPlaying.shared.isPlaying,
              let tint = NowPlaying.shared.artworkTint, tint.isColorful else { return tab.tint }
        return tint.tabColor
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
        .help(loc("Diğer sekmeler"))
    }
}

/// Açık panelin sağ üst köşesindeki Ayarlar butonu.
struct NotchSettingsButton: View {
    @Environment(\.openSettings) private var openSettings

    private let size: CGFloat = 24

    var body: some View {
        Button {
            openSettings.openInFront()
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: size, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(loc("Ayarlar"))
    }
}
