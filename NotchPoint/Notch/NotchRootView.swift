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
                color: viewModel.glowColor,
                trigger: viewModel.glowTrigger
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

    private func panelBody(shape: NotchShape) -> some View {
        ZStack(alignment: .top) {
            shape.fill(.black)

            // Çentikteki imza (açık ve kapalı): gerçek ekranda kamera çentiğinin arkasında kalır,
            // sadece ekran görüntülerinde görünür. Açıkken sekmeler çentiğin iki yanında
            // durduğu için orta boş kalır, yazı yine kameranın arkasına denk gelir.
            if viewModel.hasNotch {
                Text("NotchPoint")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(height: viewModel.closedSize.height)
            }

            if viewModel.showsMusicIndicator {
                ClosedMusicIndicator(viewModel: viewModel)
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
        // Sekme değişince (ör. Dosyalar → Müzik) panel yeni boyutuna yaylı geçer.
        .animation(NotchViewModel.tabAnimation, value: viewModel.openSize)
    }
}

/// Ajan bildiriminde çentiğin alt kenarından taşan ışık ("Point"): belirir, ~2 sn'de iki kez parlayıp söner.
/// Sadece bulanık parıltı; keskin kenarlı dolgu/çizgi yok (kullanıcı "blok" gibi durduğu için istemedi).
/// İki katman: geniş yumuşak hale + kenara yakın daha parlak dar hale. Çentiğin siyah şekli üstte çizildiği
/// için yukarı taşan kısım görünmez. Tıklamaları engellemez.
private struct NotchGlow: View {
    let width: CGFloat
    let color: Color
    let trigger: Int

    private let depth: CGFloat = 7

    /// Daire parçası (kullanıcı oval ya da yuvarlak köşeli şerit değil, daire istedi).
    private var edge: CircleSegment { CircleSegment() }

    var body: some View {
        ZStack(alignment: .top) {
            edge
                .fill(color)
                .frame(width: width * 1.08, height: depth * 2.2)
                .blur(radius: 14)
                .opacity(0.75)
            edge
                .fill(color.mix(with: .white, by: 0.35))
                .frame(width: width * 0.85, height: depth)
                .blur(radius: 7)
                .opacity(0.6)
        }
        .compositingGroup()
        .phaseAnimator([0.0, 1.0, 0.4, 1.0, 0.0], trigger: trigger) { content, phase in
            content
                .opacity(phase)
                .scaleEffect(x: 0.92 + 0.08 * phase, y: 0.3 + 0.7 * phase, anchor: .top)
        } animation: { _ in
            .easeInOut(duration: 0.4)
        }
        .allowsHitTesting(false)
    }
}

/// Daire parçası: üst kenar kiriş, alt kenar çemberin yayı. Yarıçap genişlik ve yükseklikten hesaplanır
/// (kiriş = genişlik, yayın derinliği = yükseklik).
private struct CircleSegment: Shape {
    func path(in rect: CGRect) -> Path {
        let halfChord = rect.width / 2
        let depth = max(rect.height, 0.5)
        let radius = (halfChord * halfChord + depth * depth) / (2 * depth)
        let center = CGPoint(x: rect.midX, y: rect.maxY - radius)
        let start = atan2(rect.minY - center.y, rect.minX - center.x)
        let end = atan2(rect.minY - center.y, rect.maxX - center.x)
        var path = Path()
        let steps = 48
        for step in 0...steps {
            let angle = start + (end - start) * Double(step) / Double(steps)
            let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

/// Kapalı çentikte müzik göstergesi: solda küçük kapak, sağda "çalıyor" animasyonu.
/// Orta kısım kameranın arkasında kalır.
private struct ClosedMusicIndicator: View {
    let viewModel: NotchViewModel

    var body: some View {
        let nowPlaying = NowPlaying.shared
        let side = viewModel.musicIndicatorWidth
        let artworkSize = viewModel.closedSize.height - 10

        HStack(spacing: 0) {
            AlbumArtwork(image: nowPlaying.artwork, cornerRadius: 5)
                .frame(width: artworkSize, height: artworkSize)
                .frame(width: side)
            Spacer(minLength: 0)
            PlayingBars(isPlaying: nowPlaying.isPlaying)
                .frame(width: side)
        }
        .padding(.horizontal, viewModel.topCornerRadius)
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
