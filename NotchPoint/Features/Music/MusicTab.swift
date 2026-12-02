//
//  MusicTab.swift
//  NotchPoint
//

import SwiftUI

/// Müzik sekmesi: kapak, şarkı adı, sanatçı ve önceki / oynat-duraklat / sonraki.
/// Sağda baloncuklar ("Bu şarkı ne anlatıyor?", "Sözler"); sözler açıkken sağ taraf söz alanı olur,
/// baloncuklar en sağda küçük ikonlara iner.
struct MusicTab: View {
    private let nowPlaying = NowPlaying.shared
    private let settings = AppSettings.shared

    var body: some View {
        Group {
            if nowPlaying.hasTrack {
                player
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var showsLyrics: Bool { settings.musicShowsLyrics }

    private var player: some View {
        HStack(spacing: 14) {
            AlbumArtwork(image: nowPlaying.artwork, cornerRadius: 10)
                .frame(width: 120, height: 120)

            info
                .frame(maxWidth: showsLyrics ? 160 : .infinity, maxHeight: 120, alignment: .leading)

            if showsLyrics {
                LyricsView()
                    .frame(height: 140)
                    .transition(.opacity)
            }

            bubbles
        }
        .padding(.horizontal, 8)
        .animation(.snappy, value: showsLyrics)
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(nowPlaying.title)
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1)
            Text(nowPlaying.artist)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let source = nowPlaying.source {
                Text(source.title)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 8)

            controls

            if nowPlaying.isAutomationDenied {
                Text("Kontrol için izin gerekiyor: Sistem Ayarları › Gizlilik ve Güvenlik › Otomasyon › NotchPoint")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
        }
    }

    private var songName: String { "\"\(nowPlaying.title)\" (\(nowPlaying.artist))" }

    /// Sözler (LRCLIB'den) soruya eklenir; internet ek bilgi için açık.
    private var aboutPrompt: String {
        "\(songName) şarkısı ne anlatıyor? Sözleri aşağıda, onlara bakarak anlat; "
            + "ek bilgi için internete de bakabilirsin."
    }

    /// Sözler bulunamazsa: AI sözlere ve hakkındaki yazılara internetten kendisi bakar.
    private var aboutPromptWithoutLyrics: String {
        "\(songName) şarkısı ne anlatıyor? Sözlerine ve hakkındaki bilgilere internetten bakarak anlat."
    }

    /// İnternet açık + sözler soruya eklenir (bulunursa).
    private var withLyricsPrompt: String {
        "\(songName) şarkısını şarkı sözleriyle birlikte ne anlatıyor bakar mısın? "
            + "Sözler aşağıda; gerekirse internetten de bakabilirsin."
    }

    private var bubbles: some View {
        let provider = AIChat.shared.provider
        // AI başka bir soruyu cevaplarken baloncuklar kapalı; yarıda kesilmez, soru da kaybolmaz.
        let isBusy = AIChat.shared.isRunning
        let busyTitle = "AI meşgul…"
        let busyPreview = "AI şu an başka bir soruyu cevaplıyor. Cevap bitince tekrar dene."

        return VStack(alignment: .trailing, spacing: 8) {
            MusicBubble(
                title: isBusy ? busyTitle : "Bu şarkı ne anlatıyor?",
                isCompact: showsLyrics,
                preview: isBusy ? busyPreview : aboutPrompt + "\n\n+ şarkı sözleri eklenir"
            ) {
                AIProviderIcon(provider: provider, size: 14)
            } action: {
                askWithLyrics(aboutPrompt, fallback: aboutPromptWithoutLyrics, provider: provider)
            }
            .disabled(provider.executable == nil || isBusy)
            .opacity(isBusy ? 0.5 : 1)

            MusicBubble(
                title: isBusy ? busyTitle : "Sözleriyle yorumla",
                isCompact: showsLyrics,
                preview: isBusy ? busyPreview : withLyricsPrompt + "\n\n+ şarkı sözleri eklenir"
            ) {
                AIProviderIcon(provider: provider, size: 14)
                    .overlay(alignment: .bottomTrailing) {
                        // Küçük haldeyken öbür AI baloncuğundan ayırt edilsin.
                        Image(systemName: "quote.opening")
                            .font(.system(size: 7, weight: .bold))
                            .offset(x: 4, y: 3)
                    }
            } action: {
                // Sözler bulunamazsa "Sözler aşağıda" demesin.
                askWithLyrics(withLyricsPrompt, fallback: aboutPromptWithoutLyrics, provider: provider)
            }
            .disabled(provider.executable == nil || isBusy)
            .opacity(isBusy ? 0.5 : 1)

            MusicBubble(title: showsLyrics ? "Sözleri gizle" : "Sözler", isCompact: showsLyrics, isActive: showsLyrics) {
                Image(systemName: "quote.bubble")
                    .font(.system(size: 12))
            } action: {
                settings.musicShowsLyrics.toggle()
            }
        }
    }

    /// Sözler önbellekteyse hemen, değilse LRCLIB'den alınıp (~1 sn) soruya eklenir.
    /// Bulunamazsa `fallback` sözsüz gider; AI internetten bakar.
    private func askWithLyrics(_ prompt: String, fallback: String, provider: AIProvider) {
        let title = nowPlaying.title
        let artist = nowPlaying.artist
        let duration = nowPlaying.duration

        Task {
            var context: AIChat.QuestionContext?
            if case .found(let lyrics) = await LyricsService.lyrics(title: title, artist: artist, duration: duration) {
                let text = lyrics.plain.filter { $0 != "♪" }.joined(separator: "\n")
                context = AIChat.QuestionContext(label: "Şarkı sözleri", text: "Şarkı sözleri:\n" + text)
            }
            // Şarkı soruları hep aynı "Şarkılar" sohbetinde toplanır (yoksa açılır).
            AIChat.shared.askNow(
                context == nil ? fallback : prompt,
                provider: provider,
                allowWeb: true,
                context: context,
                conversationTitle: "Şarkılar"
            )
            NotchCommands.showTab(.ai)
        }
    }

    private var controls: some View {
        HStack(spacing: 22) {
            ControlButton(symbol: "backward.fill", size: 16, action: nowPlaying.previous)
            ControlButton(symbol: nowPlaying.isPlaying ? "pause.fill" : "play.fill", size: 22, action: nowPlaying.playPause)
                .contentTransition(.symbolEffect(.replace))
            ControlButton(symbol: "forward.fill", size: 16, action: nowPlaying.next)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "music.note")
                .font(.system(size: 26))
                .foregroundStyle(.tertiary)
            Text("Şu an bir şey çalmıyor")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            Text("Spotify veya Müzik'te çalan şarkı burada görünür.")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
    }
}

/// Sağdaki baloncuk. Sözler açıkken yer kalmadığı için sadece ikon (adı üzerine gelince görünür).
/// `preview` verilirse üzerine gelince solunda AI'a gidecek sorunun tam metni görünür.
private struct MusicBubble<Icon: View>: View {
    let title: String
    var isCompact = false
    var isActive = false
    var preview: String?
    @ViewBuilder let icon: () -> Icon
    let action: () -> Void

    @State private var isHovering = false
    @State private var showsPreview = false

    var body: some View {
        button
            .onHover { isHovering = $0 }
            // Fare üzerinden geçip giderken yanıp sönmesin diye kısa gecikme.
            .task(id: isHovering) {
                if isHovering {
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                }
                showsPreview = isHovering && preview != nil
            }
            // Sistem açılır kutusu (Dosyalar'daki favoriler menüsü gibi ayrı, camlı pencere):
            // panelin kenarına taşınca kesilmez.
            .popover(isPresented: $showsPreview, arrowEdge: .bottom) {
                PreviewCard(title: title, text: preview ?? "")
            }
    }

    private var button: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                icon()
                if !isCompact {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
            }
            .frame(minWidth: isCompact ? 18 : nil, minHeight: 18)
            .padding(.horizontal, isCompact ? 7 : 12)
            .padding(.vertical, isCompact ? 7 : 8)
            .background(.white.opacity(isActive ? 0.22 : 0.1), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        // Önizlemesi olanlarda adı zaten kartta yazıyor.
        .help(preview == nil ? title : "")
    }
}

/// AI baloncuğunun önizlemesi: gönderilecek soru.
private struct PreviewCard: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(width: 260, alignment: .leading)
    }
}

private struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .frame(width: 36, height: 32)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }
}

/// Albüm kapağı; kapak yoksa nota simgeli koyu kutu.
struct AlbumArtwork: View {
    let image: NSImage?
    let cornerRadius: CGFloat

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Color.white.opacity(0.08)
                Image(systemName: "music.note")
                    .foregroundStyle(.tertiary)
            }
        }
        .clipShape(.rect(cornerRadius: cornerRadius))
    }
}

/// Kapalı çentikteki "çalıyor" animasyonu: zıplayan üç çubuk. Duraklayınca durur.
///
/// Core Animation ile çizilir: animasyon bir kez tanımlanır, sonra kareleri macOS'un çizim
/// sunucusu üretir ve uygulama her karede hiç çalışmaz. Ölçüm (2026-12-02, 60 Hz ekran):
/// SwiftUI ile her karede yeniden çizmek sürekli ~%8 CPU yiyordu; animasyonsuz ~%0,1.
struct PlayingBars: NSViewRepresentable {
    let isPlaying: Bool

    func makeNSView(context: Context) -> PlayingBarsView { PlayingBarsView() }

    func updateNSView(_ view: PlayingBarsView, context: Context) {
        view.setPlaying(isPlaying)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PlayingBarsView, context: Context) -> CGSize? {
        PlayingBarsView.size
    }
}

final class PlayingBarsView: NSView {
    static let size = CGSize(width: 3 * 3 + 2 * 2, height: 14)

    private let barWidth: CGFloat = 3
    private let spacing: CGFloat = 2
    private let minHeight: CGFloat = 5
    private let maxHeight: CGFloat = 14
    /// Eski SwiftUI sürümündeki sin(t·hız + i·1,7) dalgasıyla aynı hız ve faz: yarım periyot = π / hız.
    private let speeds: [Double] = [5.1, 6.7, 4.3]
    private var bars: [CALayer] = []
    private var isPlaying = false

    init() {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        wantsLayer = true
        for index in 0..<3 {
            let bar = CALayer()
            bar.backgroundColor = NSColor.white.withAlphaComponent(0.85).cgColor
            bar.cornerRadius = barWidth / 2
            bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: 4)
            bar.position = CGPoint(x: CGFloat(index) * (barWidth + spacing) + barWidth / 2, y: maxHeight / 2)
            layer?.addSublayer(bar)
            bars.append(bar)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setPlaying(_ playing: Bool) {
        guard playing != isPlaying else { return }
        isPlaying = playing
        for (index, bar) in bars.enumerated() {
            bar.removeAllAnimations()
            guard playing else {
                bar.bounds.size.height = 4
                continue
            }
            let halfPeriod = .pi / speeds[index]
            let animation = CABasicAnimation(keyPath: "bounds.size.height")
            animation.fromValue = minHeight
            animation.toValue = maxHeight
            animation.duration = halfPeriod
            animation.autoreverses = true
            animation.repeatCount = .infinity
            // Sinüs gibi yumuşak dönüş.
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // Çubuklar aynı anda zıplamasın: faz farkı (i·1,7 radyan) zamana çevrilir.
            animation.timeOffset = Double(index) * 1.7 / speeds[index]
            bar.bounds.size.height = minHeight
            bar.add(animation, forKey: "bounce")
        }
    }
}
