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
    private let spotify = SpotifyFeatures.shared

    /// Klavyeyle odaklanılan düğme / baloncuk (`MusicKeyboard.swift`).
    @State private var keyFocus: MusicKey?
    @FocusState private var isKeyboardFocused: Bool
    /// Arama alanına klavyeyle girilince artar (alan yazı kutusunu odaklar).
    @State private var paneFocusRequest = 0

    var body: some View {
        Group {
            if nowPlaying.hasTrack {
                player
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusable()
        .focused($isKeyboardFocused)
        .focusEffectDisabled()
        .onKeyPress(phases: .down, action: handleKey)
        // Sekme çubuğundan ↓ / ⏎ ile inilince oynat/duraklat odaklanır.
        .onChange(of: NotchKeyboard.shared.contentFocusRequest) {
            isKeyboardFocused = true
            keyFocus = .playPause
        }
        .onChange(of: NotchKeyboard.shared.isTabBarFocused) { _, onTabBar in
            if onTabBar { keyFocus = nil }
        }
        // Panel her açıldığında (sekme kapanınca görünüm kaldırılıyor): beğeni sorulur, telefondan
        // vb. değiştirilmiş olabilecek karıştırma / tekrar modu tazelenir.
        .onAppear {
            spotify.panelDidAppear()
            AppleMusicFeatures.shared.panelDidAppear()
        }
        .onDisappear { spotify.panelDidDisappear() }
    }

    private var showsLyrics: Bool { settings.musicShowsLyrics }
    private var isSpotify: Bool { nowPlaying.source == .spotify }
    /// Karıştır / tekrarla / beğen: Spotify ve Apple Music için aynı düğmeler.
    private var modes: MusicModes { MusicModes(source: nowPlaying.source) }
    /// Sağ alanda sözler yerine Spotify araması.
    private var showsSearch: Bool { isSpotify && spotify.showsSearch }
    /// Sağ alan dolu mu (sözler veya arama): bilgi sütunu daralır, baloncuklar ikona iner.
    private var showsRightPane: Bool { showsLyrics || showsSearch }

    private var player: some View {
        HStack(spacing: 14) {
            AlbumArtwork(image: nowPlaying.artwork, cornerRadius: 10)
                .frame(width: 120, height: 120)
                .contextMenu {
                    if isSpotify {
                        Button(loc("Albümü baştan çal"), systemImage: "square.stack") {
                            spotify.playCurrentAlbum()
                        }
                        .disabled(!spotify.isConnected)
                    }
                }

            info
                .frame(maxWidth: showsRightPane ? 170 : .infinity, maxHeight: 120, alignment: .leading)

            if showsSearch {
                // Alandan Esc (veya en üstte ↑ / sağa çıkış) ile büyüteç baloncuğuna dönülür.
                SpotifySearchPane(focusRequest: paneFocusRequest) {
                    keyFocus = .search
                    isKeyboardFocused = true
                }
                    .frame(height: 140)
                    .transition(.opacity)
            } else if showsLyrics {
                LyricsView()
                    .frame(height: 140)
                    .transition(.opacity)
            }

            bubbles
        }
        .padding(.horizontal, 8)
        .animation(.snappy, value: showsLyrics)
        .animation(.snappy, value: showsSearch)
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(nowPlaying.title)
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
                if let isLiked = modes.isLiked {
                    Button(action: modes.toggleLike) {
                        Image(systemName: modes.likeSymbol(isLiked: isLiked))
                            .font(.system(size: 14))
                            .foregroundStyle(isLiked ? modes.likeColor : .white.opacity(0.7))
                            .contentTransition(.symbolEffect(.replace))
                            .padding(3)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .keyFocusRing(keyFocus == .like)
                    .help(modes.likeHelp(isLiked: isLiked))
                }
            }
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
                Text(loc("Kontrol için izin gerekiyor: Sistem Ayarları › Gizlilik ve Güvenlik › Otomasyon › NotchPoint"))
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            } else if isSpotify, let notice = spotify.notice {
                // Spotify'dan kısa bilgi/hata (ör. "Sıraya eklendi"); birkaç saniye sonra kaybolur.
                Text(notice)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .transition(.opacity)
            }
        }
        .animation(.snappy, value: spotify.notice)
    }

    private var songName: String { "\"\(nowPlaying.title)\" (\(nowPlaying.artist))" }

    /// Sadece internet: sözler eklenmez, AI kendisi bakar.
    private var aboutPrompt: String {
        loc("\(songName) şarkısının anlatısı ne? İnternete bakabilirsin.")
    }

    /// Sözler (LRCLIB'den) soruya eklenir; internet de açık. Sözler bulunamazsa `aboutPrompt` gider.
    private var withLyricsPrompt: String {
        loc("\(songName) şarkısının anlatısı ne? Sana sözlerini veriyorum, ayrıca internete de bakabilirsin.")
    }

    private var bubbles: some View {
        let provider = AIChat.shared.provider
        // AI başka bir soruyu cevaplarken baloncuklar kapalı; yarıda kesilmez, soru da kaybolmaz.
        let isBusy = AIChat.shared.isRunning
        let busyTitle = loc("AI meşgul…")
        let busyPreview = loc("AI şu an başka bir soruyu cevaplıyor. Cevap bitince tekrar dene.")

        // Spotify'da 4. baloncuk (arama) var; küçük haldeyken alt alta sığsın diye aralık daralır.
        return VStack(alignment: .trailing, spacing: showsRightPane && isSpotify ? 4 : 8) {
            MusicBubble(
                title: isBusy ? busyTitle : loc("Bu şarkı ne anlatıyor?"),
                isCompact: showsRightPane,
                preview: isBusy ? busyPreview : aboutPrompt
            ) {
                AIProviderIcon(provider: provider, size: 14)
            } action: {
                ask(aboutPrompt, context: nil, provider: provider)
            }
            .disabled(provider.executable == nil || isBusy)
            .opacity(isBusy ? 0.5 : 1)
            .keyFocusRing(keyFocus == .askAbout)

            MusicBubble(
                title: isBusy ? busyTitle : loc("Sözleriyle yorumla"),
                isCompact: showsRightPane,
                preview: isBusy ? busyPreview : withLyricsPrompt + loc("\n\n+ şarkı sözleri eklenir")
            ) {
                AIProviderIcon(provider: provider, size: 14)
                    .overlay(alignment: .bottomTrailing) {
                        // Küçük haldeyken öbür AI baloncuğundan ayırt edilsin.
                        Image(systemName: "quote.opening")
                            .font(.system(size: 7, weight: .bold))
                            .offset(x: 4, y: 3)
                    }
            } action: {
                // Sözler bulunamazsa "sözlerini veriyorum" demesin.
                askWithLyrics(withLyricsPrompt, fallback: aboutPrompt, provider: provider)
            }
            .disabled(provider.executable == nil || isBusy)
            .opacity(isBusy ? 0.5 : 1)
            .keyFocusRing(keyFocus == .askWithLyrics)

            // Geniş halde Sözler ile büyüteç yan yana (yükseklik 3 baloncuğu geçmesin);
            // küçük halde ikonlar alt alta.
            if showsRightPane {
                lyricsBubble
                if isSpotify { searchBubble }
            } else {
                HStack(spacing: 6) {
                    lyricsBubble
                    if isSpotify { searchBubble }
                }
            }
        }
    }

    /// Sözler ve arama aynı alanı paylaşır; biri açılınca öbürü kapanır.
    private var lyricsBubble: some View {
        MusicBubble(title: showsLyrics ? loc("Sözleri gizle") : loc("Sözler"), isCompact: showsRightPane, isActive: showsLyrics) {
            Image(systemName: "quote.bubble")
                .font(.system(size: 12))
        } action: {
            spotify.showsSearch = false
            settings.musicShowsLyrics.toggle()
        }
        .keyFocusRing(keyFocus == .lyrics)
    }

    private var searchBubble: some View {
        MusicBubble(title: showsSearch ? loc("Aramayı kapat") : loc("Spotify'da ara"), isCompact: true, isActive: showsSearch) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
        } action: {
            if !spotify.showsSearch { settings.musicShowsLyrics = false }
            spotify.showsSearch.toggle()
        }
        .keyFocusRing(keyFocus == .search)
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
                context = AIChat.QuestionContext(label: loc("Şarkı sözleri"), text: loc("Şarkı sözleri:\n") + text)
            }
            ask(context == nil ? fallback : prompt, context: context, provider: provider)
        }
    }

    /// Şarkı soruları hep aynı "Şarkılar" sohbetinde toplanır (yoksa açılır); internet açık.
    private func ask(_ prompt: String, context: AIChat.QuestionContext?, provider: AIProvider) {
        AIChat.shared.askNow(
            prompt,
            provider: provider,
            allowWeb: true,
            context: context,
            conversationTitle: loc("Şarkılar")
        )
        NotchCommands.showTab(.ai)
    }

    private var controls: some View {
        // Sağ alan doluyken bilgi sütunu dar (170 pt); düğmeler sıkışır.
        // Karıştır/tekrarla yoksa sadece üç düğme kalır, aralık açılır.
        let hasModeButtons = modes.isShuffling != nil || modes.repeatMode != nil
        return HStack(spacing: hasModeButtons ? (showsRightPane ? 0 : 8) : 22) {
            if let isShuffling = modes.isShuffling {
                ControlButton(symbol: "shuffle", size: 13, isActive: isShuffling, width: 28, action: modes.toggleShuffle)
                    .keyFocusRing(keyFocus == .shuffle)
                    .help(isShuffling ? loc("Karıştırmayı kapat") : loc("Karıştır"))
            }
            ControlButton(symbol: "backward.fill", size: 16, action: nowPlaying.previous)
                .keyFocusRing(keyFocus == .previous)
            ControlButton(symbol: nowPlaying.isPlaying ? "pause.fill" : "play.fill", size: 22, action: nowPlaying.playPause)
                .contentTransition(.symbolEffect(.replace))
                .keyFocusRing(keyFocus == .playPause)
            ControlButton(symbol: "forward.fill", size: 16, action: nowPlaying.next)
                .keyFocusRing(keyFocus == .next)
            if let repeatMode = modes.repeatMode {
                ControlButton(
                    symbol: repeatMode == .track ? "repeat.1" : "repeat",
                    size: 13,
                    isActive: repeatMode != .off,
                    width: 28,
                    action: modes.cycleRepeatMode
                )
                .keyFocusRing(keyFocus == .repeatMode)
                .help(repeatMode == .off ? loc("Tekrarla") : repeatMode == .context ? loc("Sadece bu şarkıyı tekrarla") : loc("Tekrarı kapat"))
            }
        }
    }

    // MARK: - Klavye

    /// Ekrandaki sırayla, görünen kontroller.
    private var controlKeys: [MusicKey] {
        var keys: [MusicKey] = []
        if modes.isShuffling != nil { keys.append(.shuffle) }
        keys += [.previous, .playPause, .next]
        if modes.repeatMode != nil { keys.append(.repeatMode) }
        if modes.isLiked != nil { keys.append(.like) }
        return keys
    }

    /// Yukarıdan aşağı, görünen ve basılabilen baloncuklar.
    private var bubbleKeys: [MusicKey] {
        var keys: [MusicKey] = []
        if AIChat.shared.provider.executable != nil, !AIChat.shared.isRunning {
            keys += [.askAbout, .askWithLyrics]
        }
        keys.append(.lyrics)
        if isSpotify { keys.append(.search) }
        return keys
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard nowPlaying.hasTrack else {
            if press.key == .upArrow || press.key == .escape { NotchKeyboard.shared.focusTabBar() }
            return .handled
        }
        let navigator = MusicKeyNavigator(controls: controlKeys, bubbles: bubbleKeys, hasPane: showsSearch)
        // Odak yoksa (ör. fareyle açılmış) ilk ok oynat/duraklat'a gelir.
        guard let current = keyFocus, controlKeys.contains(current) || bubbleKeys.contains(current) else {
            if press.key == .escape { NotchKeyboard.shared.focusTabBar() } else { keyFocus = .playPause }
            return .handled
        }

        let direction: MusicKeyNavigator.MoveDirection
        switch press.key {
        case .leftArrow: direction = .left
        case .rightArrow: direction = .right
        case .upArrow: direction = .up
        case .downArrow: direction = .down
        case .return, .space:
            perform(current)
            return .handled
        case .escape:
            NotchKeyboard.shared.focusTabBar()
            return .handled
        default:
            return .ignored
        }

        switch navigator.target(from: current, direction) {
        case .key(let key): keyFocus = key
        case .tabBar: NotchKeyboard.shared.focusTabBar()
        case .pane: paneFocusRequest += 1
        case .none: break
        }
        return .handled
    }

    private func perform(_ key: MusicKey) {
        let provider = AIChat.shared.provider
        switch key {
        case .shuffle: modes.toggleShuffle()
        case .previous: nowPlaying.previous()
        case .playPause: nowPlaying.playPause()
        case .next: nowPlaying.next()
        case .repeatMode: modes.cycleRepeatMode()
        case .like: modes.toggleLike()
        case .askAbout: ask(aboutPrompt, context: nil, provider: provider)
        case .askWithLyrics: askWithLyrics(withLyricsPrompt, fallback: aboutPrompt, provider: provider)
        case .lyrics:
            spotify.showsSearch = false
            settings.musicShowsLyrics.toggle()
        case .search:
            if !spotify.showsSearch { settings.musicShowsLyrics = false }
            spotify.showsSearch.toggle()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "music.note")
                .font(.system(size: 26))
                .foregroundStyle(.tertiary)
            Text(loc("Şu an bir şey çalmıyor"))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            Text(loc("Spotify veya Müzik'te çalan şarkı burada görünür."))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
    }
}
