//
//  NotchViewModel.swift
//  NotchPoint
//

import SwiftUI

enum NotchTab: String, CaseIterable, Identifiable {
    case files, clipboard, ai, music

    var id: String { rawValue }

    var title: String {
        switch self {
        case .files: loc("Dosyalar")
        case .clipboard: loc("Pano")
        case .ai: "AI"
        case .music: loc("Müzik")
        }
    }

    var symbol: String {
        switch self {
        case .files: "folder.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .ai: "sparkle"
        case .music: "music.note"
        }
    }

    /// Simgesinin arkasındaki yuvarlağın rengi.
    var tint: Color {
        switch self {
        case .files: .softBlue
        case .clipboard: .softTeal
        case .ai: .softPurple
        case .music: .softYellow
        }
    }
}

/// Açık panelin boyutu. Ayarlar'dan sekme başına seçilir (Müzik hariç, o sabit).
enum PanelSize: String, Codable, CaseIterable, Identifiable {
    case medium, large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .medium: loc("Orta")
        case .large: loc("Büyük")
        }
    }

    var dimensions: CGSize {
        switch self {
        case .medium: CGSize(width: 640, height: 300)
        // Dosyalar'da ızgaraya 3 tam satır sığacak yükseklik.
        case .large: CGSize(width: 800, height: 390)
        }
    }

    /// Müzik sekmesi: kapak + şarkı bilgisi + kontroller için alçak panel.
    /// Genişlik, çentiğin iki yanındaki sekmelerin sığması için Orta ile aynı.
    static let musicDimensions = CGSize(width: 640, height: 200)
}

/// Çentik panelinin paylaşılan durumu.
@Observable
final class NotchViewModel {
    /// Sekme değişimi ve panel boyutu için tek animasyon. Sekme çubuğu ile panel farklı yaylarla
    /// hareket edince boyutu farklı sekmeler arasında geçerken çubuk sallanıyordu.
    static let tabAnimation = Animation.spring(response: 0.38, dampingFraction: 0.8)

    /// Bildirim ışığı yanan ajan; `glowTrigger` her artışta bir kez oynatır.
    private(set) var glowAgent: CodingAgent?
    private(set) var glowTrigger = 0
    /// Işığı yanan ve sırada bekleyen ajanlar: aynı anda gelen bildirimler birbirini ezmesin, art arda yansın.
    private var glowQueue: [CodingAgent] = []
    var isGlowing: Bool { !glowQueue.isEmpty }

    func flashGlow(_ agent: CodingAgent) {
        guard !glowQueue.contains(agent) else { return }
        glowQueue.append(agent)
        if glowQueue.count == 1 { playGlowQueue() }
    }

    /// Ayarlar'da ışık rengi seçilirken: çentik seçim boyunca yanık kalır (rengi anında izler), son değişiklikten az sonra söner.
    private(set) var glowPreviewAgent: CodingAgent?
    @ObservationIgnored private var glowPreviewTask: Task<Void, Never>?

    func previewGlow(_ agent: CodingAgent) {
        glowPreviewAgent = agent
        glowPreviewTask?.cancel()
        glowPreviewTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { glowPreviewAgent = nil }
        }
    }

    private func playGlowQueue() {
        Task {
            while let agent = glowQueue.first {
                glowAgent = agent
                glowTrigger += 1
                try? await Task.sleep(for: NotchGlow.flashDuration)
                glowQueue.removeFirst()
            }
        }
    }

    var isOpen = false {
        didSet { noteClipboardSeen() }
    }
    var selectedTab: NotchTab = .files {
        didSet { noteClipboardSeen() }
    }

    /// Panel Pano sekmesinde açıkken (açılınca ya da Pano'ya geçince) çağrılır.
    @ObservationIgnored var onClipboardSeen: (() -> Void)?

    private func noteClipboardSeen() {
        if isOpen, selectedTab == .clipboard { onClipboardSeen?() }
    }

    /// Panel kapalıyken bekleyen olayın sekmesi: imleç gelince bu sekme açılacak (`LatestEvent`).
    var upcomingTab: NotchTab?

    /// İzin ya da cevap bekleyen ajan varken imleçle hep AI açılır, sonradan başka bir olay olsa da. Ayarlar'da AI için
    /// öngörü kapatıldıysa açılmaz.
    var opensOnWaitingAgent: Bool {
        AppSettings.shared.aiOpensOnNotice && AgentInbox.shared.hasWaiting
    }

    /// İmzadaki noktanın sekmesi: açıkken seçili sekme, kapalıyken açılacak olan.
    var signatureTab: NotchTab {
        if isOpen { return selectedTab }
        return opensOnWaitingAgent ? .ai : upcomingTab ?? selectedTab
    }

    var hasNotch = true
    var closedSize = CGSize(width: 185, height: 32)

    /// Seçili sekmenin açık panel boyutu; sekme değişince panel yaylı animasyonla bu boyuta geçer.
    var openSize: CGSize {
        if selectedTab == .music { return PanelSize.musicDimensions }
        return AppSettings.shared.panelSize(for: selectedTab).dimensions
    }

    /// Panelden bir sürükleme başladığında özellikler bunu `true` yapar;
    /// `true` iken panel kapanmaz.
    var isDragging = false

    // Gerçek çentikte üst köşeler dışa doğru kıvrılarak menü çubuğuna bağlanır.
    var topCornerRadius: CGFloat {
        if isOpen { return 14 }
        return hasNotch ? 6 : 0
    }

    var bottomCornerRadius: CGFloat {
        if isOpen { return 24 }
        return hasNotch ? 10 : closedSize.height / 2
    }

    /// Müzik çalarken kapalı çentiğin iki yanına eklenen alan (solda kapak, sağda animasyon).
    var musicIndicatorWidth: CGFloat { closedSize.height + 8 }

    var showsMusicIndicator: Bool { !isOpen && NowPlaying.shared.isPlaying }

    /// Kapalı gövde: müzik çalıyorsa iki yana genişler (Dynamic Island gibi).
    var closedBodySize: CGSize {
        guard NowPlaying.shared.isPlaying else { return closedSize }
        return CGSize(width: closedSize.width + musicIndicatorWidth * 2, height: closedSize.height)
    }

    /// Şeklin toplam boyutu: gövde + her iki yanda üst köşe kıvrımı.
    var shapeSize: CGSize {
        let body = isOpen ? openSize : closedBodySize
        return CGSize(width: body.width + topCornerRadius * 2, height: body.height)
    }

    /// Seçili sekmenin açık şeklinin kapladığı alan (hover ve tıklama alanı için).
    var panelSize: CGSize {
        CGSize(width: openSize.width + 14 * 2, height: openSize.height)
    }

    /// Pencerenin sabit boyutu: en büyük panele yetecek kadar. Sekme değişince pencere
    /// yeniden boyutlandırılmaz (titreme yapıyordu); sadece içindeki şekil animasyonla değişir.
    static let windowSize = CGSize(
        width: PanelSize.large.dimensions.width + 14 * 2,
        height: PanelSize.large.dimensions.height
    )
}
