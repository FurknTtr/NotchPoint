//
//  MusicTab.swift
//  NotchPoint
//

import SwiftUI

/// Müzik sekmesi: kapak, şarkı adı, sanatçı ve önceki / oynat-duraklat / sonraki.
/// Sağda baloncuklar ("Sözler", arama); sözler açıkken sağ taraf söz alanı olur,
/// baloncuklar en sağda küçük ikonlara iner.
struct MusicTab: View {
    @Environment(\.openSettings) private var openSettings
    private let nowPlaying = NowPlaying.shared
    private let settings = AppSettings.shared
    private let spotify = SpotifyFeatures.shared
    private let appleSearch = AppleMusicSearch.shared
    private let artistProfile = ArtistProfile.shared

    /// Klavyeyle odaklanılan düğme / baloncuk (`MusicKeyboard.swift`).
    @State private var keyFocus: MusicKey?
    /// Beğeniye çıkılan kontrol (↓ ile oraya dönülür).
    @State private var lastControl = MusicKey.playPause
    @FocusState private var isKeyboardFocused: Bool
    /// Arama alanına klavyeyle girilince artar (alan yazı kutusunu odaklar).
    @State private var paneFocusRequest = 0

    var body: some View {
        Group {
            if nowPlaying.hasTrack || finished != nil {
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
        // Arama kutusuna geçilince düğmedeki çerçeve kalmasın.
        .onChange(of: SpotifyPaneKeyboard.shared.isFieldFocused) { _, onField in
            if onField { keyFocus = nil }
        }
        .onChange(of: AppleMusicSearchKeyboard.shared.isFieldFocused) { _, onField in
            if onField { keyFocus = nil }
        }
        // Panel her açıldığında (sekme kapanınca görünüm kaldırılıyor): beğeni sorulur, telefondan
        // vb. değiştirilmiş olabilecek karıştırma / tekrar modu tazelenir.
        .onAppear {
            // İlk kez: Otomasyon izni burada, zaman sınırı olmadan sorulur (pencere kendiliğinden kapanmaz).
            if nowPlaying.needsAutomationPermission {
                Task { await nowPlaying.requestAutomationPermission() }
            }
            spotify.panelDidAppear()
            AppleMusicFeatures.shared.panelDidAppear()
            artistProfile.tabDidAppear()
        }
        .onDisappear {
            spotify.panelDidDisappear()
            artistProfile.tabDidDisappear()
        }
    }

    /// Apple Music'te bitip yerine yenisi gelmeyen şarkı: aynı yerde soluk durur, yanında "Tekrar çal" çıkar.
    private var finished: NowPlaying.Finished? { nowPlaying.hasTrack ? nil : nowPlaying.finished }
    private var showsLyrics: Bool { settings.musicShowsLyrics && finished == nil }
    private var isSpotify: Bool { nowPlaying.source == .spotify }
    /// Karıştır / tekrarla / beğen: Spotify ve Apple Music için aynı düğmeler.
    private var modes: MusicModes { MusicModes(source: nowPlaying.source) }
    /// Apple Music çalıyor ve araması kullanılabiliyor.
    private var hasAppleSearch: Bool { nowPlaying.source == .appleMusic && AppleMusicSearch.isAvailable }
    /// Sağ alanda sözler yerine arama (çalan uygulamanınki).
    private var showsSearch: Bool { (isSpotify && spotify.showsSearch) || (hasAppleSearch && appleSearch.showsSearch) }
    /// Sağ alan dolu mu (sözler veya arama): bilgi sütunu daralır, baloncuklar ikona iner.
    private var showsRightPane: Bool { showsLyrics || showsSearch }

    private var player: some View {
        HStack(spacing: 14) {
            AlbumArtwork(image: finished?.song.cover?.image ?? nowPlaying.artwork, cornerRadius: 10)
                .frame(width: 120, height: 120)
                .opacity(finished == nil ? 1 : 0.5)
                .contextMenu {
                    if isSpotify {
                        Button(loc("Albümü baştan çal"), systemImage: "square.stack") {
                            spotify.playCurrentAlbum()
                        }
                        .disabled(!spotify.isConnected)
                    }
                }

            Group {
                if let finished { finishedInfo(finished) } else { info }
            }
            .frame(maxWidth: showsRightPane ? 170 : .infinity, maxHeight: 120, alignment: .leading)

            if showsSearch {
                Group {
                    if isSpotify {
                        SpotifySearchPane(focusRequest: paneFocusRequest, onExit: leavePane)
                    } else {
                        AppleMusicSearchPane(focusRequest: paneFocusRequest, onExit: leavePane)
                    }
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
        .overlayPreferenceValue(ArtistNameAnchorKey.self) { ArtistChoicesOverlay(anchor: $0) }
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                MarqueeText(nowPlaying.title, font: .system(size: 16, weight: .semibold))
                if let isLiked = modes.isLiked {
                    Button(action: modes.toggleLike) {
                        Image(systemName: modes.likeSymbol(isLiked: isLiked))
                            .font(.system(size: 14))
                            .foregroundStyle(isLiked ? modes.accentColor : .white.opacity(0.7))
                            .contentTransition(.symbolEffect(.replace))
                            .padding(3)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .keyFocusRing(keyFocus == .like)
                    .help(modes.likeHelp(isLiked: isLiked))
                } else if showsLockedSpotifyButtons {
                    lockedButton(symbol: "heart", size: 14, lockOffset: CGSize(width: 1, height: 1))
                } else if nowPlaying.source == .appleMusic {
                    // Yıldız henüz bilinmiyor: yeri boş durur, ad ve sanatçı zıplamaz.
                    Image(systemName: "star").font(.system(size: 14)).padding(3).hidden()
                }
            }
            ArtistNameButton()

            Spacer(minLength: 8)

            controls

            notices
        }
        .animation(.snappy, value: spotify.notice)
        .animation(.snappy, value: appleSearch.notice)
        .animation(.snappy, value: artistProfile.notice)
    }

    private func finishedInfo(_ finished: NowPlaying.Finished) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                MarqueeText(finished.song.title, font: .system(size: 16, weight: .semibold))
                    .opacity(0.7)
                // Çalan şarkıdaki yıldızın yeri: ad ve sanatçı aynı hizada kalır.
                Image(systemName: "star").font(.system(size: 14)).padding(3).hidden()
            }
            MarqueeText(finished.song.artist.isEmpty ? loc("Bitti") : loc("\(finished.song.artist) · bitti"), font: .system(size: 13))
                .foregroundStyle(.secondary)

            Spacer(minLength: 8)

            MusicBubble(title: loc("Tekrar çal")) {
                Image(systemName: "play.fill")
                    .font(.system(size: 11))
            } action: {
                replay()
            }
            .opacity(hasControlPermission ? 1 : 0.35)
            .keyFocusRing(keyFocus == .playPause)

            notices
        }
        .animation(.snappy, value: appleSearch.notice)
    }

    private func replay() {
        guard let finished else { return }
        controlAction { appleSearch.replay(finished) }()
    }

    /// Düğmelerin altındaki kısa bilgi ya da hata.
    @ViewBuilder
    private var notices: some View {
        if nowPlaying.isAutomationDenied || nowPlaying.needsAutomationPermission {
            automationNotice
        } else if let notice = artistProfile.notice {
            Text(notice)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .transition(.opacity)
        } else if isSpotify, let notice = spotify.notice {
            // Spotify'dan kısa bilgi/hata (ör. "Sıraya eklendi"); birkaç saniye sonra kaybolur.
            HStack(spacing: 6) {
                Text(notice)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if spotify.noticeOffersConnect {
                    Button(loc("Bağlan")) { openSettings.openInFront(.music) }
                        .controlSize(.mini)
                }
            }
            .transition(.opacity)
        } else if hasAppleSearch, let notice = appleSearch.notice {
            Text(notice)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .transition(.opacity)
        }
    }

    private var bubbles: some View {
        // Hep alt alta: ↑ ↓ ile gezilirken ekrandaki yerleriyle tutsun.
        VStack(alignment: .trailing, spacing: showsRightPane ? 4 : 8) {
            // Biten şarkıda sözler yok; yeri boş durur ki büyüteç kaymasın.
            lyricsBubble
                .opacity(finished == nil ? 1 : 0)
                .disabled(finished != nil)
                .accessibilityHidden(finished != nil)
            if hasSearch { searchBubble }
        }
    }

    /// Sözler ve arama aynı alanı paylaşır; biri açılınca öbürü kapanır.
    private var lyricsBubble: some View {
        MusicBubble(title: showsLyrics ? loc("Sözleri gizle") : loc("Sözler"), isCompact: showsRightPane, isActive: showsLyrics) {
            Image(systemName: "quote.bubble")
                .font(.system(size: 12))
        } action: {
            toggleLyrics()
        }
        .keyFocusRing(keyFocus == .lyrics)
    }

    private var searchBubble: some View {
        MusicBubble(title: showsSearch ? loc("Aramayı kapat") : (isSpotify ? loc("Spotify'da ara") : loc("Apple Music'te ara")), isCompact: true, isActive: showsSearch) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
        } action: {
            toggleSearch()
        }
        .keyFocusRing(keyFocus == .search)
    }

    private var hasSearch: Bool { isSpotify || hasAppleSearch }

    private func toggleLyrics() {
        spotify.showsSearch = false
        appleSearch.showsSearch = false
        settings.musicShowsLyrics.toggle()
    }

    private func toggleSearch() {
        if !showsSearch { settings.musicShowsLyrics = false }
        if isSpotify { spotify.showsSearch.toggle() } else { appleSearch.toggle() }
    }

    /// Otomasyon izni yoksa (sorulmadı ya da reddedildi) oynatma düğmeleri çalışmaz: soluk görünür, basınca izin
    /// istenir ya da reddedildiyse Sistem Ayarları açılır.
    private var hasControlPermission: Bool {
        !nowPlaying.needsAutomationPermission && !nowPlaying.isAutomationDenied
    }

    private func controlAction(_ action: @escaping () -> Void) -> () -> Void {
        {
            if hasControlPermission {
                action()
            } else if nowPlaying.needsAutomationPermission {
                Task { await nowPlaying.requestAutomationPermission() }
            } else {
                nowPlaying.openAutomationSettings()
            }
        }
    }

    private var controls: some View {
        // Sağ alan doluyken bilgi sütunu dar (170 pt); düğmeler sıkışır.
        // Karıştır/tekrarla yoksa sadece üç düğme kalır, aralık açılır.
        let hasModeButtons = modes.isShuffling != nil || modes.repeatMode != nil
        return HStack(spacing: hasModeButtons ? (showsRightPane ? 0 : 8) : 22) {
            if let isShuffling = modes.isShuffling {
                ControlButton(
                    symbol: "shuffle",
                    size: 13,
                    isActive: isShuffling,
                    activeColor: modes.accentColor,
                    width: 28,
                    action: controlAction(modes.toggleShuffle)
                )
                    .keyFocusRing(keyFocus == .shuffle)
                    .help(isShuffling ? loc("Karıştırmayı kapat") : loc("Karıştır"))
            }
            ControlButton(symbol: "backward.fill", size: 16, action: controlAction(nowPlaying.previous))
                .keyFocusRing(keyFocus == .previous)
            ControlButton(symbol: nowPlaying.isPlaying ? "pause.fill" : "play.fill", size: 22, action: controlAction(nowPlaying.playPause))
                .contentTransition(.symbolEffect(.replace))
                .keyFocusRing(keyFocus == .playPause)
            ControlButton(symbol: "forward.fill", size: 16, action: controlAction(nowPlaying.next))
                .keyFocusRing(keyFocus == .next)
            if let repeatMode = modes.repeatMode {
                ControlButton(
                    symbol: repeatMode == .track ? "repeat.1" : "repeat",
                    size: 13,
                    isActive: repeatMode != .off,
                    activeColor: modes.accentColor,
                    width: 28,
                    action: controlAction(modes.cycleRepeatMode)
                )
                .keyFocusRing(keyFocus == .repeatMode)
                .help(repeatMode == .off ? loc("Tekrarla") : repeatMode == .context ? loc("Sadece bu şarkıyı tekrarla") : loc("Tekrarı kapat"))
            } else if showsLockedSpotifyButtons {
                lockedButton(symbol: "repeat", size: 13, lockOffset: CGSize(width: 4, height: 3))
                    .frame(width: 28, height: 32)
            }
        }
        .opacity(hasControlPermission ? 1 : 0.35)
    }

    /// Spotify çalıyor ama Spotify'a bağlanılmamış: beğen ve tekrarla soluk ve kilitli görünür. Kilit olmadan soluk
    /// kalp "bu şarkıyı beğenmemişsin" gibi okunuyordu.
    private var showsLockedSpotifyButtons: Bool { isSpotify && !spotify.isConnected }

    /// Basınca ne gerektiğini söyler; yanındaki "Bağlan" Ayarlar › Müzik'i açar (Ayarlar kendiliğinden açılmaz).
    private func lockedButton(symbol: String, size: CGFloat, lockOffset: CGSize) -> some View {
        Button {
            spotify.explainLocked()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size))
                .foregroundStyle(.white.opacity(0.35))
                // Kilit simgenin sağ alt köşesinde, yerleşimde yer tutmadan: dar sütunda düğmeler kaymasın. Kalp aşağı
                // doğru daraldığı için onda daha içeride durur (`lockOffset`).
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 8))
                        .foregroundStyle(.white.opacity(0.7))
                        .offset(lockOffset)
                }
                .padding(3)
                // Basılan alan sadece sağa, kilidi içine alacak kadar taşar.
                .contentShape(Rectangle().inset(by: -4).offset(x: 4))
        }
        .buttonStyle(.plain)
        .help(loc("Spotify'a bağlanınca açılır"))
    }

    // MARK: - Klavye

    /// Ekrandaki sırayla, görünen kontroller (beğeni bunların üstünde, ayrı).
    private var controlKeys: [MusicKey] {
        if finished != nil { return [.playPause] }
        var keys: [MusicKey] = []
        if modes.isShuffling != nil { keys.append(.shuffle) }
        keys += [.previous, .playPause, .next]
        if modes.repeatMode != nil { keys.append(.repeatMode) }
        return keys
    }

    /// Yukarıdan aşağı, görünen ve basılabilen baloncuklar.
    private var bubbleKeys: [MusicKey] {
        var keys: [MusicKey] = finished == nil ? [.lyrics] : []
        if hasSearch { keys.append(.search) }
        return keys
    }

    /// Arama alanında yazı kutusu var mı (Spotify bağlı değilken yok, girilecek yer de yok).
    private var hasSearchField: Bool { showsSearch && (!isSpotify || spotify.isConnected) }

    private var hasLike: Bool { finished == nil && modes.isLiked != nil }

    private var navigator: MusicKeyNavigator {
        MusicKeyNavigator(controls: controlKeys, hasLike: hasLike, bubbles: bubbleKeys,
                          hasPane: hasSearchField, lastControl: lastControl)
    }

    /// Arama alanından klavyeyle çıkış: ← son kontrole, → Sözler'e, ↑ / Esc büyütece.
    private func leavePane(_ direction: MusicKeyNavigator.MoveDirection) {
        let target = switch direction {
        case .left: navigator.leftOfPane
        case .right: navigator.rightOfPane
        case .up, .down: MusicKeyNavigator.Target.key(.search)
        }
        if case .key(let key) = target { keyFocus = key }
        isKeyboardFocused = true
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        // Arama kutusunda yazarken tuşlar kutudan önce buraya geliyor (ölçüldü). Karışılmazsa kutuya gider; yoksa ilk harf
        // kayboluyor, boşluk da oynat/duraklat'a basıyordu.
        if showsSearch, SpotifyPaneKeyboard.shared.isFieldFocused || AppleMusicSearchKeyboard.shared.isFieldFocused { return .ignored }
        // Sanatçı listesi açıkken Esc önce onu kapatır.
        if press.key == .escape, !artistProfile.choices.isEmpty {
            artistProfile.choices = []
            return .handled
        }
        if continueTyping(press) { return .handled }
        guard nowPlaying.hasTrack || finished != nil else {
            if press.key == .upArrow || press.key == .escape { NotchKeyboard.shared.focusTabBar() }
            return .handled
        }
        let focusable = controlKeys + bubbleKeys + (hasLike ? [.like] : [])
        // Odak yoksa (ör. fareyle açılmış) ilk ok oynat/duraklat'a gelir.
        guard let current = keyFocus, focusable.contains(current) else {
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
        case .key(let key):
            if key == .like { lastControl = current }
            keyFocus = key
        case .tabBar: NotchKeyboard.shared.focusTabBar()
        case .pane: paneFocusRequest += 1
        case .none: break
        }
        return .handled
    }

    /// Arama açıkken bir düğmeye (ör. sonuçtaki ▶) tıklamak odağı kutudan alıyor (ölçüldü); yazmaya devam edilirse yazı
    /// kaldığı yerden kutuya girer. Klavyeyle bir düğme seçiliyse tuşlar onundur.
    private func continueTyping(_ press: KeyPress) -> Bool {
        guard hasSearchField, keyFocus == nil,
              press.modifiers.isDisjoint(with: [.command, .control]) else { return false }
        let isText = !press.characters.isEmpty && press.characters.unicodeScalars.allSatisfy {
            // Denetim karakterleri ve ok/işlev tuşlarının özel kodları yazı değil.
            $0.value >= 0x20 && $0.value != 0x7F && !(0xF700...0xF8FF).contains($0.value)
        }
        guard isText || press.key == .delete else { return false }
        if isText {
            if isSpotify { spotify.searchText += press.characters } else { appleSearch.searchText += press.characters }
        }
        paneFocusRequest += 1
        return true
    }

    private func perform(_ key: MusicKey) {
        switch key {
        case .shuffle: controlAction(modes.toggleShuffle)()
        case .previous: controlAction(nowPlaying.previous)()
        case .playPause: if finished != nil { replay() } else { controlAction(nowPlaying.playPause)() }
        case .next: controlAction(nowPlaying.next)()
        case .repeatMode: controlAction(modes.cycleRepeatMode)()
        case .like: modes.toggleLike()
        case .lyrics: toggleLyrics()
        case .search: toggleSearch()
        }
    }

    /// Otomasyon izni: sorulmadıysa "İzin ver" (sekme açılınca kendiliğinden de sorulur), reddedildiyse Sistem Ayarları.
    private var automationNotice: some View {
        HStack(spacing: 6) {
            Text(nowPlaying.needsAutomationPermission
                 ? loc("Kontrol için \(nowPlaying.automationAppName) izni gerekiyor.")
                 : loc("\(nowPlaying.automationAppName) kontrolüne izin verilmedi."))
                .font(.system(size: 10))
                .foregroundStyle(.orange)
                .lineLimit(2)
            Button(nowPlaying.needsAutomationPermission ? loc("İzin ver") : loc("Sistem Ayarları")) {
                if nowPlaying.needsAutomationPermission {
                    Task { await nowPlaying.requestAutomationPermission() }
                } else {
                    nowPlaying.openAutomationSettings()
                }
            }
            .controlSize(.mini)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            if nowPlaying.isAutomationDenied || nowPlaying.needsAutomationPermission {
                automationNotice
                    .padding(.bottom, 6)
            }
            Image(systemName: "music.note")
                .font(.system(size: 26))
                .foregroundStyle(.tertiary)
            Text(loc("Şu an bir şey çalmıyor"))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            // Aramadan basılan şarkı çalmayıp Müzik'i durdurduysa nedeni burada yazar.
            Text(appleSearch.notice ?? loc("Spotify veya Müzik'te çalan şarkı burada görünür."))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
    }
}
