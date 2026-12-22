//
//  SpotifyFeatures.swift
//  NotchPoint
//

import AppKit

/// Müzik sekmesindeki Spotify'a özel işler: beğenme, karıştırma, tekrarla, albümü çalma ve arama.
/// Beğenme/tekrarla/arama Web API ister (Ayarlar › Müzik'ten bağlanılır); karıştırma ve çalma
/// AppleScript ile gider, bağlantı gerektirmez.
@Observable
final class SpotifyFeatures {
    static let shared = SpotifyFeatures()

    /// Sağ alanda (sözlerin yerinde) arama açık mı.
    var showsSearch = false

    /// Çalan şarkı beğenilmiş mi (`nil`: bilinmiyor / bağlı değil / yerel dosya).
    private(set) var isLiked: Bool?
    /// Karıştırma açık mı (`nil`: Spotify kapalı).
    private(set) var isShuffling: Bool?
    /// Tekrar modu (`nil`: bilinmiyor / bağlı değil).
    private(set) var repeatMode: MusicRepeatMode?

    /// Yazdıkça ~0,3 sn sonra aranır (her harfte Spotify'a istek gitmesin).
    var searchText = "" {
        didSet {
            guard searchText != oldValue else { return }
            scheduleSearch()
        }
    }
    private(set) var searchResults: [SpotifyTrack] = []
    private(set) var isSearching = false
    private(set) var canLoadMoreResults = false

    var isSearchActive: Bool { !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Kısa bilgi veya hata (ör. "Sıraya eklendi"); birkaç saniye görünür.
    private(set) var notice: String?
    /// Bildirimin yanında "Bağlan" düğmesi gösterilsin mi (bağlı değilken kilitli düğmeye basıldı).
    private(set) var noticeOffersConnect = false

    @ObservationIgnored private var currentURI: String?
    @ObservationIgnored private var likeTask: Task<Void, Never>?
    @ObservationIgnored private var shuffleCheckTask: Task<Void, Never>?
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    private init() {
        // Spotify penceresinden çıkınca (orada karıştır/tekrar değiştirilmiş olabilir) yeniden okunur.
        // Sistem olayı; sürekli sorgulama yok.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard app?.bundleIdentifier == SpotifyController.bundleID,
                      NowPlaying.shared.source == .spotify
                else { return }
                self?.refreshPlaybackModes()
            }
        }
    }

    var isConnected: Bool { SpotifyAuth.shared.isConnected }

    // MARK: - Çalan değişince

    /// NowPlaying çağırır: Spotify'da şarkı değişti (veya ilk kez göründü).
    func trackDidChange(uri: String?) {
        currentURI = uri
        likeTask?.cancel()
        isLiked = nil
        // Beğeni sadece Müzik paneli açıkken sorulur; kapalıyken şarkı başına istek gitmez.
        if isPanelVisible { refreshLike() }
        refreshPlaybackModes()
    }

    /// Müzik sekmesi panelde görünüyor mu (MusicTab görünür/kaybolurken bildirir).
    @ObservationIgnored private var isPanelVisible = false

    /// Müzik paneli açıldı: beğeni (henüz bilinmiyorsa) ve karıştırma/tekrar okunur.
    func panelDidAppear() {
        isPanelVisible = true
        if isLiked == nil { refreshLike() }
        refreshPlaybackModes()
    }

    func panelDidDisappear() {
        isPanelVisible = false
    }

    /// Karıştırma ve tekrar modunu Spotify'dan yeniden okur. Spotify bunlar değişince haber
    /// vermiyor; Spotify penceresinden değiştirilince düğmeler geride kalmasın diye şarkı
    /// değişince ve Müzik paneli her açıldığında çağrılır (1 AppleScript + 1 küçük istek).
    func refreshPlaybackModes() {
        // Az önce düğmeyle değiştirildiyse Spotify henüz eski değeri bildiriyor olabilir
        // (~1–1,5 sn); o kontrol kendisi okuyacak.
        if shuffleCheckTask == nil {
            Task { isShuffling = await SpotifyController.fetchShuffling() }
        }
        refreshRepeatMode()
    }

    private func refreshLike() {
        likeTask?.cancel()
        // Yerel dosyalar (spotify:local:…) beğenilemez.
        guard isConnected, let uri = currentURI, uri.hasPrefix("spotify:track:") || uri.hasPrefix("spotify:episode:") else { return }
        likeTask = Task {
            let saved = try? await SpotifyAPI.isSaved(uri)
            guard !Task.isCancelled, uri == currentURI else { return }
            isLiked = saved
        }
    }

    private func refreshRepeatMode() {
        guard isConnected else {
            repeatMode = nil
            return
        }
        Task {
            if let mode = try? await SpotifyAPI.repeatMode() { repeatMode = mode }
        }
    }

    // MARK: - Beğenme

    func toggleLike() {
        guard let uri = currentURI, let wasLiked = isLiked else { return }
        // Önce ekranda değişir; Spotify reddederse geri alınır.
        isLiked = !wasLiked
        Task {
            do {
                try await SpotifyAPI.setSaved(uri, saved: !wasLiked)
            } catch {
                if uri == currentURI { isLiked = wasLiked }
                show(error)
            }
        }
    }

    // MARK: - Karıştırma / tekrarla / albüm

    /// Spotify komutu hemen uygular ama yeni durumu ~1–1,5 sn sonra bildiriyor (ölçüldü, 2026-12-02).
    /// Hemen geri okuyunca eski değer geliyor, düğme değişmemiş gibi kalıyordu. Bu yüzden düğme
    /// anında değişir; gerçek durum son tıklamadan 2 sn sonra bir kez kontrol edilir.
    func toggleShuffle() {
        guard let isShuffling else { return }
        let target = !isShuffling
        self.isShuffling = target
        shuffleCheckTask?.cancel()
        shuffleCheckTask = Task {
            await SpotifyController.setShuffling(target)
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self.isShuffling = await SpotifyController.fetchShuffling()
            shuffleCheckTask = nil
        }
    }

    /// Spotify'daki sıra: kapalı → tekrarla (albüm/liste) → sadece bu şarkı → kapalı.
    func cycleRepeatMode() {
        guard let current = repeatMode else { return }
        let next: MusicRepeatMode = switch current {
        case .off: .context
        case .context: .track
        case .track: .off
        }
        repeatMode = next
        Task {
            do {
                try await SpotifyAPI.setRepeatMode(next)
            } catch {
                if repeatMode == next { repeatMode = current }
                show(error)
            }
        }
    }

    /// Çalan şarkının albümünü baştan çalar.
    func playCurrentAlbum() {
        Task {
            do {
                guard let albumURI = try await SpotifyAPI.currentAlbumURI() else { return }
                play(uris: nil, contextURI: albumURI, fallbackURI: albumURI)
            } catch {
                show(error)
            }
        }
    }

    // MARK: - Arama sonucu

    func play(_ track: SpotifyTrack) {
        play(uris: [track.uri], contextURI: nil, fallbackURI: track.uri)
    }

    /// Şarkı listesi (ör. Beğenilen Şarkılar; Web API'de ona çalınabilir bir liste adresi yok):
    /// `trackURI`'den başlar, listedeki sonrakilerle devam eder.
    func play(tracks uris: [String], from trackURI: String?) {
        guard let first = trackURI ?? uris.first else { return }
        play(uris: uris, contextURI: nil, offsetURI: first, fallbackURI: first)
    }

    /// Albüm/liste içinden bir şarkı: o şarkıdan başlar, albüm oradan devam eder.
    /// `trackURI` yoksa albüm baştan çalar.
    func play(context contextURI: String, from trackURI: String?) {
        play(uris: nil, contextURI: contextURI, offsetURI: trackURI,
             fallbackURI: trackURI ?? contextURI, fallbackContext: trackURI == nil ? nil : contextURI)
    }

    /// Web API ile çalar (Spotify arka planda kalır). Etkin oynatıcı yoksa (404, ör. Spotify yeni
    /// açılmış ve hiç çalmamış) AppleScript'e düşülür; o Spotify penceresini öne getirebilir.
    private func play(
        uris: [String]?,
        contextURI: String?,
        offsetURI: String? = nil,
        fallbackURI: String,
        fallbackContext: String? = nil
    ) {
        Task {
            do {
                try await SpotifyAPI.play(uris: uris, contextURI: contextURI, offsetURI: offsetURI)
            } catch SpotifyAPI.APIError.http(404, _) {
                // Yedek yol Spotify'ı öne getirir; kullanıcı başka yerdeyse gizlenip oraya dönülür.
                let previous = NSWorkspace.shared.frontmostApplication
                await SpotifyController.play(uri: fallbackURI, context: fallbackContext)
                if previous?.bundleIdentifier != SpotifyController.bundleID {
                    SpotifyController.hideAfterActivation(returningTo: previous)
                }
            } catch {
                show(error)
            }
        }
    }

    func addToQueue(_ track: SpotifyTrack) {
        Task {
            do {
                try await SpotifyAPI.addToQueue(track.uri)
                showMessage(loc("Sıraya eklendi: \(track.title)"))
            } catch {
                show(error)
            }
        }
    }

    // MARK: - Arama

    private func scheduleSearch() {
        searchTask?.cancel()
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, isConnected else {
            searchResults = []
            canLoadMoreResults = false
            isSearching = false
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            isSearching = true
            defer { if !Task.isCancelled { isSearching = false } }
            do {
                let results = try await SpotifyAPI.search(text)
                guard !Task.isCancelled else { return }
                searchResults = results
                canLoadMoreResults = results.count == 10
            } catch {
                if !Task.isCancelled { show(error) }
            }
        }
    }

    func loadMoreResults() {
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSearching else { return }
        isSearching = true
        Task {
            defer { isSearching = false }
            do {
                let more = try await SpotifyAPI.search(text, offset: searchResults.count)
                // Bu arada başka bir şey yazıldıysa eski aramanın devamı eklenmez.
                guard text == searchText.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
                searchResults += more
                canLoadMoreResults = more.count == 10
            } catch {
                show(error)
            }
        }
    }

    // MARK: - Mesaj

    private func show(_ error: Error) {
        showMessage(error.localizedDescription)
    }

    /// Bağlı değilken soluk gösterilen düğmeye (beğen, tekrarla) basılınca: ne gerektiğini söyler.
    func explainLocked() {
        showMessage(loc("Beğenme ve tekrarlama için Spotify'a bağlan."), offersConnect: true)
    }

    /// Bağlı değilken sanatçı adına basılınca (sanatçının kimliği Web API'den geliyor).
    func explainArtistLocked() {
        showMessage(loc("Sanatçının profilini açmak için Spotify'a bağlan."), offersConnect: true)
    }

    private func showMessage(_ message: String, offersConnect: Bool = false) {
        notice = message
        noticeOffersConnect = offersConnect
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(offersConnect ? 6 : 4))
            guard !Task.isCancelled else { return }
            notice = nil
            noticeOffersConnect = false
        }
    }
}
