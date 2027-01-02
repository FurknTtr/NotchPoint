//
//  AppleMusicSearch.swift
//  NotchPoint
//

import AppKit
import MusicKit

/// Apple Music kataloğunda bulunan şarkı.
struct AppleMusicSong: Identifiable {
    let id = UUID()
    /// Apple Music kataloğundaki numarası.
    let songID: String
    let title: String
    let artist: String
    let album: String
    /// Satırdaki küçük kapak.
    let imageURL: URL?
    var duration: Double = 0
    /// Soldaki büyük kapak.
    var coverURL: URL?

    /// Müzik'in bildirdiği şarkıyla aynı biçimde kimlik: çalan satır bununla bulunur.
    var trackID: String? { AppleMusicController.trackID(name: title, artist: artist, album: album) }
}

/// Müzik sekmesinde Apple Music araması. Arama MusicKit ile burada, çalma `AppleMusicHelper` ile Müzik uygulamasında.
@Observable
final class AppleMusicSearch {
    static let shared = AppleMusicSearch()

    /// Yardımcının çalışmadığı bir macOS sürümü çıkarsa arama yalnızca buradan kapatılır; büyüteç de kaybolur.
    static let isAvailable = true

    /// Sağ alanda (sözlerin yerinde) arama açık mı.
    var showsSearch = false

    /// Yazdıkça ~0,3 sn sonra aranır (her harfte Apple'a istek gitmesin).
    var searchText = "" {
        didSet {
            guard searchText != oldValue else { return }
            scheduleSearch()
        }
    }
    private(set) var searchResults: [AppleMusicSong] = []
    private(set) var isSearching = false
    private(set) var canLoadMoreResults = false
    /// Sonuçların yerinde görünen yazı (sonuç yok, internet yok, cevap yok).
    private(set) var searchMessage: String?
    /// Arama izni verilmedi; sonuçların yerinde nasıl verileceği yazar.
    private(set) var needsPermission = false
    /// Kısa bilgi ya da hata (ör. "Sıraya eklendi"); birkaç saniye görünür.
    private(set) var notice: String?
    /// Basılan, Müzik'te henüz başlamamış şarkı: satırı hemen seçili görünür, kapağında işaret döner.
    private(set) var startingSongID: AppleMusicSong.ID?

    var isSearchActive: Bool { !query.isEmpty }
    private var query: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }

    private nonisolated static let pageSize = 10

    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var playTask: Task<Void, Never>?
    @ObservationIgnored private var queueTask: Task<Void, Never>?
    /// Buradan çalınan son şarkı ve Müzik'in ona verdiği kimlik: albüm adı Müzik'te başka yazılsa da satırı bulunur.
    private var played: (songID: String, trackID: String?)?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    private init() {}

    // MARK: - İzin

    /// Büyütece basıldı. İzin ilk basışta istenir: yazarken araya pencere girmez, kişi neden sorulduğunu görür.
    func toggle() {
        showsSearch.toggle()
        guard showsSearch else { return }
        Task {
            guard await Self.requestPermissionIfNeeded(), !isSearchActive else { return }
            // Anahtar, mağaza ve bağlantı kişi yazmaya başlamadan hazır olsun; ilk arama bunları beklemesin.
            _ = try? await Self.search("a", offset: 0, limit: 1)
        }
    }

    static func requestPermissionIfNeeded() async -> Bool {
        let status = MusicAuthorization.currentStatus
        return await (status == .notDetermined ? MusicAuthorization.request() : status) == .authorized
    }

    /// macOS reddedilen izni bir daha sormaz; yalnızca Sistem Ayarları'ndan açılabilir.
    func openPermissionSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Media") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Alan göründü: izin bu arada Sistem Ayarları'ndan verildiyse yazılan aranır.
    func paneDidAppear() {
        if needsPermission, MusicAuthorization.currentStatus == .authorized { scheduleSearch() }
    }

    // MARK: - Arama

    private func scheduleSearch() {
        searchTask?.cancel()
        searchMessage = nil
        needsPermission = false
        let text = query
        guard !text.isEmpty else {
            searchResults = []
            canLoadMoreResults = false
            isSearching = false
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await load(text, offset: 0)
        }
    }

    func loadMoreResults() {
        guard isSearchActive, !isSearching else { return }
        // Bu arada başka bir şey yazılırsa iş iptal edilir; eski aramanın devamı eklenmez.
        searchTask = Task { await load(query, offset: searchResults.count) }
    }

    private func load(_ text: String, offset: Int) async {
        isSearching = true
        defer { if !Task.isCancelled { isSearching = false } }
        let isAllowed = await Self.requestPermissionIfNeeded()
        guard !Task.isCancelled else { return }
        guard isAllowed else {
            searchResults = []
            canLoadMoreResults = false
            needsPermission = true
            return
        }
        do {
            let page = try await Self.search(text, offset: offset)
            guard !Task.isCancelled else { return }
            let songs = page.songs
            searchResults = offset == 0 ? songs : searchResults + songs.filter { new in !searchResults.contains { $0.songID == new.songID } }
            canLoadMoreResults = page.isFull
            searchMessage = searchResults.isEmpty ? loc("Sonuç yok") : nil
        } catch {
            guard !Task.isCancelled else { return }
            searchResults = []
            canLoadMoreResults = false
            searchMessage = Self.message(for: error)
        }
    }

    private static func search(_ text: String, offset: Int, limit: Int = pageSize) async throws -> (songs: [AppleMusicSong], isFull: Bool) {
        var request = MusicCatalogSearchRequest(term: text, types: [Song.self])
        request.limit = limit
        request.offset = offset
        let response = try await retrying { try await request.response() }
        // Çalınamayan şarkılar (ör. henüz yayınlanmamış) gösterilmez: Müzik onda hata vermeden duruyor (ölçüldü).
        let songs = response.songs.filter { $0.playParameters != nil }.map { song in
            AppleMusicSong(songID: song.id.rawValue, title: song.title, artist: song.artistName, album: song.albumTitle ?? "",
                           imageURL: song.artwork?.url(width: 56, height: 56), duration: song.duration ?? 0,
                           coverURL: song.artwork?.url(width: 300, height: 300))
        }
        return (songs, response.songs.count == limit)
    }

    /// Yeni kayıtlı uygulamada Apple'ın sunucusu arada isteği geri çeviriyor (ölçüldü, 2027-01-01); beklemeden, en çok
    /// iki kez daha sorulur.
    static func retrying<Response>(_ request: () async throws -> Response) async throws -> Response {
        for _ in 1...2 {
            do {
                return try await request()
            } catch is DecodingError {
                // Boş cevap (401); MusicKit bunu "bozuk veri" diye bildiriyor.
            } catch is MusicTokenRequestError {
                // MusicKit anahtar hatasını saklayıp Apple'a bir daha sormuyor; anahtar yeniden istenir.
                _ = try await MusicDataRequest.tokenProvider.developerToken(options: .ignoreCache)
                MusicDataRequest.tokenProvider = DefaultMusicTokenProvider()
            }
            try Task.checkCancellation()
        }
        return try await request()
    }

    private static func isOffline(_ error: Error) -> Bool {
        [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains((error as? URLError)?.code)
    }

    static func message(for error: Error) -> String {
        isOffline(error) ? loc("İnternet bağlantısı yok.") : loc("Apple Music cevap vermedi. Biraz sonra yeniden dene.")
    }

    // MARK: - Çalma

    func play(_ song: AppleMusicSong) {
        // Başlamasını beklerken yeniden basmak şarkıyı baştan başlatmasın.
        guard startingSongID != song.id else { return }
        playTask?.cancel()
        notice = nil
        startingSongID = song.id
        let pressedOver = NowPlaying.shared.settled.trackID
        playTask = Task {
            defer {
                if !Task.isCancelled {
                    startingSongID = nil
                    // Başladıysa yerini zaten gerçeğine bırakmıştır; çalmadıysa eskisine dönülür.
                    NowPlaying.shared.endPreview()
                }
            }
            guard await hasSubscription(), !Task.isCancelled else { return }
            let previewTask = Task { await showPreview(of: song, pressedOver: pressedOver) }
            let started = await AppleMusicHelper.play(songID: song.songID, title: song.title)
            previewTask.cancel()
            guard !Task.isCancelled else { return }
            if started {
                played = (song.songID, NowPlaying.shared.trackID)
            } else {
                show(loc("Şarkı çalınamadı: \(song.title)"))
            }
        }
    }

    /// "Tekrar çal": şarkı aramadan açılmışsa oradan, bir listeden çalıyorduysa listesinin o yerinden, ikisi de
    /// olmazsa (ör. Müzik'te katalogdan açılmış) aramayla bulunup çalınır.
    func replay(_ finished: NowPlaying.Finished) {
        let song = finished.song
        playTask?.cancel()
        startingSongID = nil
        notice = nil
        // Ad, kapak ve renk hemen geri gelir; çalmazsa "bitti" haline dönülür.
        NowPlaying.shared.show(song, pressedOver: nil)
        playTask = Task {
            defer { if !Task.isCancelled { NowPlaying.shared.endPreview() } }
            if finished.songID == nil, let place = finished.place,
               let started = await AppleMusicHelper.hasStarted(song.title, after: {
                   await AppleMusicController.play(playlistID: place.playlistID, from: place.trackID)
               }) {
                if !started, !Task.isCancelled { show(loc("Şarkı çalınamadı: \(song.title)")) }
                return
            }
            var songID = finished.songID
            if songID == nil, !Task.isCancelled, await Self.requestPermissionIfNeeded() {
                songID = try? await Self.find(title: song.title, artist: song.artist, album: song.album)?.songID
            }
            guard !Task.isCancelled else { return }
            guard let songID else {
                show(loc("Şarkı çalınamadı: \(song.title)"))
                return
            }
            guard await hasSubscription(), !Task.isCancelled else { return }
            let started = await AppleMusicHelper.play(songID: songID, title: song.title)
            guard !Task.isCancelled else { return }
            if started {
                played = (songID, NowPlaying.shared.trackID)
            } else {
                show(loc("Şarkı çalınamadı: \(song.title)"))
            }
        }
    }

    /// Ad, kapak ve renk birlikte geçsin diye önce satırdaki kapak alınır (zaten inmiş, ~1 ms); büyüğü gelince
    /// yerine geçer.
    private func showPreview(of song: AppleMusicSong, pressedOver: String?) async {
        guard let small = await Self.cover(at: song.imageURL), !Task.isCancelled else { return }
        let nowPlaying = NowPlaying.shared
        nowPlaying.show(.init(title: song.title, artist: song.artist, album: song.album, trackID: song.trackID,
                              duration: song.duration, cover: small), pressedOver: pressedOver)
        guard let large = await Self.cover(at: song.coverURL), !Task.isCancelled else { return }
        nowPlaying.sharpenPreview(large, of: song.trackID)
    }

    private static func cover(at url: URL?) async -> NowPlaying.Cover? {
        guard let url else { return nil }
        let request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad)
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return await NowPlaying.cover(from: data)
    }

    /// Abonelik yoksa bunu söyler. Okunamazsa engel olunmaz; çalmazsa zaten hata yazısı çıkar.
    private func hasSubscription() async -> Bool {
        guard let subscription = try? await MusicSubscription.current, !subscription.canPlayCatalogContent else { return true }
        show(loc("Çalmak için Apple Music aboneliği gerekiyor."))
        return false
    }

    // MARK: - Sıra

    func addToQueue(_ song: AppleMusicSong) {
        // Yazı yardımcının kapanmasını beklemez (~0,4 sn); eklenemezse düzeltilir.
        show(loc("Sıraya eklendi: \(song.title)"))
        inOrder { await self.enqueue(song) }
    }

    /// Art arda eklenenler basıldıkları sırayla gider; listeden eklenen önce arandığı için öne geçilebiliyordu.
    private func inOrder(_ work: @escaping () async -> Void) {
        let previous = queueTask
        queueTask = Task {
            await previous?.value
            await work()
        }
    }

    /// Çalma listesindeki şarkı: Müzik listelerde katalog numarasını vermiyor, şarkı önce aramayla bulunur.
    func addToQueue(_ track: AppleMusicPlaylistTrack) {
        inOrder { [self] in
            guard await Self.requestPermissionIfNeeded() else {
                show(loc("Sıraya eklemek için Apple Music izni gerekiyor."))
                return
            }
            let found: AppleMusicSong?
            do {
                found = try await Self.find(title: track.title, artist: track.artist, album: track.album)
            } catch {
                show(Self.message(for: error))
                return
            }
            // Başka bir şarkıyı eklemektense eklenemediği söylenir.
            guard let song = found else {
                show(loc("Sıraya eklenemedi: \(track.title)"))
                return
            }
            show(loc("Sıraya eklendi: \(song.title)"))
            await enqueue(song)
        }
    }

    /// Adı ve sanatçısı aynı olan şarkı; varsa albümü de tutan. Yoksa `nil`.
    private static func find(title: String, artist: String, album: String) async throws -> AppleMusicSong? {
        let same = try await search("\(title) \(artist)", offset: 0).songs
            .filter { NowPlaying.isSame($0.title, title) && NowPlaying.isSame($0.artist, artist) }
        return same.first { NowPlaying.isSame($0.album, album) } ?? same.first
    }

    private func enqueue(_ song: AppleMusicSong) async {
        guard await hasSubscription() else { return }
        if !(await AppleMusicHelper.addToQueue(songID: song.songID)) { show(loc("Sıraya eklenemedi: \(song.title)")) }
    }

    // MARK: - Çalan şarkı

    /// Kapağa basınca ve boşlukta: çalan şarkıda duraklat / devam, diğerlerinde çal.
    func playOrToggle(_ song: AppleMusicSong) {
        if startingSongID == nil, isCurrent(song) { NowPlaying.shared.playPause() } else { play(song) }
    }

    /// Çalan şarkı buradan açıldıysa katalog numarası.
    var currentSongID: String? { songID(of: NowPlaying.shared.trackID) }

    func songID(of trackID: String?) -> String? {
        guard let played, played.trackID == trackID else { return nil }
        return played.songID
    }

    /// Listeden şarkı seçildi: aynı şarkı önce aramadan açılmış olsa da artık listeden çalıyor.
    func forgetPlayed() { played = nil }

    func isCurrent(_ song: AppleMusicSong) -> Bool {
        guard NowPlaying.shared.source == .appleMusic, let current = NowPlaying.shared.trackID else { return false }
        if let played, played.trackID == current { return played.songID == song.songID }
        return current == song.trackID
    }

    private func show(_ message: String) {
        notice = message
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            notice = nil
        }
    }
}
