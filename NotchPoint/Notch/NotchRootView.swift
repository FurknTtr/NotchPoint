//
//  NotchRootView.swift
//  NotchPoint
//

import SwiftUI

/// Panelin kök görünümü: siyah çentik şekli ve açıkken sekmeli içerik.
struct NotchRootView: View {
    let viewModel: NotchViewModel
    /// İmleç SwiftUI içeriğine girip çıktığında denetleyiciye haber verir.
    var onHoverChange: () -> Void = {}

    var body: some View {
        let shape = NotchShape(
            topCornerRadius: viewModel.topCornerRadius,
            bottomCornerRadius: viewModel.bottomCornerRadius
        )

        ZStack(alignment: .top) {
            // Çentiğin altından sarkan ışık noktası; şeklin alt kenarına yapışık.
            // Kamera çentiğinin düz alt kenarı boyunca ince, uçları yuvarlak ışık (müzik çıkıntıları hariç).
            NotchGlow(
                width: viewModel.closedSize.width - viewModel.bottomCornerRadius * 2,
                color: viewModel.glowAgent?.glowColor ?? .clear,
                trigger: viewModel.glowTrigger,
                previewColor: viewModel.glowPreviewAgent?.glowColor,
                waitingColors: viewModel.isOpen || viewModel.isGlowing ? [] : AgentInbox.shared.unseenWaitingAgents.map(\.glowColor)
            )
                .padding(.top, viewModel.shapeSize.height)
                .animation(NotchViewModel.tabAnimation, value: viewModel.shapeSize)

            panelBody(shape: shape)

            // Sekmeler büyüyüp küçülen şeklin dışında, sabit pencerede durur: şeklin içindeyken
            // boyut animasyonunun her karesinde yeniden yerleşip kayıyorlardı.
            if viewModel.isOpen {
                NotchTabBar(
                    selection: Bindable(viewModel).selectedTab,
                    tabs: NotchTab.allCases,
                    notchWidth: viewModel.closedSize.width
                )
                .frame(width: NotchTabBar.width, height: viewModel.closedSize.height)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
        }
        .onHover { _ in onHoverChange() }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    private var showsMusicBackdrop: Bool {
        viewModel.selectedTab == .music
            || (AppSettings.shared.musicBackdropEverywhere && NowPlaying.shared.isPlaying)
    }

    private func panelBody(shape: NotchShape) -> some View {
        ZStack(alignment: .top) {
            shape.fill(.black)

            // Kapağın renginden soluk bir arka plan: Müzik sekmesinde; şarkı çalarken (ayar açıksa) diğer
            // sekmelerde de, aynı güçte (%35'e kısılmış hâli fazla sönük bulundu).
            if viewModel.isOpen, let tint = NowPlaying.shared.artworkTint, showsMusicBackdrop {
                MusicBackdrop(tint: tint, accent: NowPlaying.shared.artworkAccent, isPlaying: NowPlaying.shared.isPlaying, isAnimated: AppSettings.shared.musicMotion,
                              rate: MusicTempo.shared.rate)
                    // Hedef boyut (şeklinki değil): sekme geçişinde şekil büyüyüp küçülürken ışıklar her karede
                    // baştan kurulmasın, geçiş başına bir kez kurulsun.
                    .frame(width: viewModel.openSize.width, height: viewModel.openSize.height)
                    .transition(.opacity)
            }

            // İmza (açık ve kapalı): çentikli ekranda kameranın arkasında kalır, sadece ekran görüntülerinde
            // görünür; çentiksiz ekranda hapın içinde durur. Nokta, imleç gelince açılacak sekmenin renginde.
            NotchSignature(tab: viewModel.signatureTab)
                .frame(height: viewModel.closedSize.height)
                .offset(x: -viewModel.shapeOffset)

            if viewModel.showsClosedIndicators {
                ClosedIndicators(viewModel: viewModel)
                    .transition(.opacity)
            }

            if viewModel.isOpen {
                NotchContentView(viewModel: viewModel)
                    .padding(.horizontal, viewModel.topCornerRadius + 16)
                    .padding(.bottom, 14)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
        }
        .frame(width: viewModel.shapeSize.width, height: viewModel.shapeSize.height, alignment: .top)
        .clipShape(shape)
        // Kronometre yalnızca sağa genişletir; kameranın önündeki kısım yerinde kalır.
        .offset(x: viewModel.shapeOffset)
        // Sekme değişince (ör. Dosyalar → Müzik) panel yeni boyutuna yaylı geçer.
        .animation(NotchViewModel.tabAnimation, value: viewModel.openSize)
        .animation(NotchViewModel.tabAnimation, value: viewModel.stopwatchWidth)
    }
}

/// Kapalı çentiğin göstergeleri: müzik çalarken solda küçük kapak, sağda "çalıyor" animasyonu; en sağda kronometre
/// (duraklatılınca soluk). Orta kısım kameranın arkasında kalır.
private struct ClosedIndicators: View {
    let viewModel: NotchViewModel

    var body: some View {
        let nowPlaying = NowPlaying.shared
        let sides = viewModel.closedSides
        let artworkSize = viewModel.closedSize.height - 10

        HStack(spacing: 0) {
            if nowPlaying.isPlaying {
                AlbumArtwork(image: nowPlaying.artwork, cornerRadius: 5)
                    .frame(width: artworkSize, height: artworkSize)
                    .frame(width: sides.left)
            }
            Color.clear
                .frame(width: viewModel.closedSize.width)
            HStack(spacing: 8) {
                if nowPlaying.isPlaying {
                    PlayingBars(isPlaying: true)
                }
                if viewModel.stopwatchWidth > 0 {
                    StopwatchTime()
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(Stopwatch.shared.isRunning ? 0.9 : 0.45))
                        .fixedSize()
                }
            }
            .frame(width: sides.right)
        }
        .frame(height: viewModel.closedSize.height)
    }
}

/// Açık paneldeki Ayarlar butonu + seçili sekmenin içeriği.
struct NotchContentView: View {
    @Bindable var viewModel: NotchViewModel

    var body: some View {
        VStack(spacing: 10) {
            // Üst şerit: sekmeler bunun üstünde, sabit pencerede durur (NotchRootView).
            // Ayarlar dişlisi (ve yanındaki Caffeinate düğmesi) ise şeklin köşesiyle birlikte hareket eder.
            // İkisi de 24 pt'lik simge düğmesi; aralık dar (eskiden anahtar vardı, 6 pt'ti).
            HStack(spacing: 2) {
                if AppSettings.shared.showsCaffeinateToggle {
                    CaffeinateToggle()
                }
                NotchSettingsButton()
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .frame(height: viewModel.closedSize.height)
            // Köşeye yakın dursun; içerik kenar boşluğunun bir kısmını geri al.
            .padding(.horizontal, -8)
            // Caffeinate'in durum yazısı şeridin altına taşıyor; sekme içeriğinin altında kalmasın.
            .zIndex(1)

            Group {
                switch viewModel.selectedTab {
                case .files: FilesTab()
                case .clipboard: ClipboardTab()
                case .ai: AgentsTab()
                case .music: MusicTab()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Ortadaki "● NotchPoint" yazısı.
private struct NotchSignature: View {
    let tab: NotchTab

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tab.tint)
                .frame(width: 7, height: 7)
                .animation(.easeInOut(duration: 0.3), value: tab)
            Text("NotchPoint")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.9))
        }
    }
}
