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
    let imageURL: URL?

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

    var isSearchActive: Bool { !query.isEmpty }
    private var query: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }

    private static let pageSize = 10

    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var playTask: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    private init() {}

    // MARK: - İzin

    /// Büyütece basıldı. İzin ilk basışta istenir: yazarken araya pencere girmez, kişi neden sorulduğunu görür.
    func toggle() {
        showsSearch.toggle()
        if showsSearch { Task { await Self.requestPermissionIfNeeded() } }
    }

    private static func requestPermissionIfNeeded() async -> Bool {
        let status = MusicAuthorization.currentStatus
        return await (status == .notDetermined ? MusicAuthorization.request() : status) == .authorized
    }

    /// macOS reddedilen izni bir daha sormaz; yalnızca Sistem Ayarları'ndan açılabilir.
    func openPermissionSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Media") {
            NSWorkspace.shared.open(url)
        }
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

    private static func search(_ text: String, offset: Int) async throws -> (songs: [AppleMusicSong], isFull: Bool) {
        var request = MusicCatalogSearchRequest(term: text, types: [Song.self])
        request.limit = pageSize
        request.offset = offset
        let response: MusicCatalogSearchResponse
        do {
            response = try await request.response()
        } catch where !isOffline(error) && !Task.isCancelled {
            // Apple'ın sunucusu arada isteği boş cevapla (401) geri çeviriyor, MusicKit bunu "bozuk veri" diye
            // bildiriyor (ölçüldü, 2027-01-01). Bir kez daha denenir. MusicKit anahtar hatasını saklayıp Apple'a bir
            // daha sormuyor (ölçüldü: tek 404'ten sonra bütün aramalar); bu yüzden anahtar yeniden istenir.
            try await Task.sleep(for: .seconds(1))
            _ = try await MusicDataRequest.tokenProvider.developerToken(options: .ignoreCache)
            MusicDataRequest.tokenProvider = DefaultMusicTokenProvider()
            response = try await request.response()
        }
        // Çalınamayan şarkılar (ör. henüz yayınlanmamış) gösterilmez: Müzik onda hata vermeden duruyor (ölçüldü).
        let songs = response.songs.filter { $0.playParameters != nil }.map { song in
            AppleMusicSong(songID: song.id.rawValue, title: song.title, artist: song.artistName, album: song.albumTitle ?? "",
                           imageURL: song.artwork?.url(width: 56, height: 56))
        }
        return (songs, response.songs.count == pageSize)
    }

    private static func isOffline(_ error: Error) -> Bool {
        [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains((error as? URLError)?.code)
    }

    private static func message(for error: Error) -> String {
        isOffline(error) ? loc("İnternet bağlantısı yok.") : loc("Apple Music cevap vermedi. Biraz sonra yeniden dene.")
    }

    // MARK: - Çalma

    func play(_ song: AppleMusicSong) {
        playTask?.cancel()
        notice = nil
        playTask = Task {
            guard await hasSubscription(), !Task.isCancelled else { return }
            let started = await AppleMusicHelper.play(songID: song.songID, title: song.title)
            guard !started, !Task.isCancelled else { return }
            show(loc("Şarkı çalınamadı: \(song.title)"))
        }
    }

    /// Abonelik yoksa bunu söyler. Okunamazsa engel olunmaz; çalmazsa zaten hata yazısı çıkar.
    private func hasSubscription() async -> Bool {
        guard let subscription = try? await MusicSubscription.current, !subscription.canPlayCatalogContent else { return true }
        show(loc("Çalmak için Apple Music aboneliği gerekiyor."))
        return false
    }

    // MARK: - Sıra

    func addToQueue(_ song: AppleMusicSong) {
        Task { await enqueue(song) }
    }

    /// Çalma listesindeki şarkı: Müzik listelerde katalog numarasını vermiyor, şarkı önce aramayla bulunur.
    func addToQueue(_ track: AppleMusicPlaylistTrack) {
        Task {
            guard await Self.requestPermissionIfNeeded() else {
                show(loc("Sıraya eklemek için Apple Music izni gerekiyor."))
                return
            }
            let found: [AppleMusicSong]
            do {
                found = try await Self.search("\(track.title) \(track.artist)", offset: 0).songs
            } catch {
                show(Self.message(for: error))
                return
            }
            let same = found.filter { Self.same($0.title, track.title) && Self.same($0.artist, track.artist) }
            // Başka bir şarkıyı eklemektense eklenemediği söylenir.
            guard let song = same.first(where: { Self.same($0.album, track.album) }) ?? same.first else {
                show(loc("Sıraya eklenemedi: \(track.title)"))
                return
            }
            await enqueue(song)
        }
    }

    private func enqueue(_ song: AppleMusicSong) async {
        guard await hasSubscription() else { return }
        let added = await AppleMusicHelper.addToQueue(songID: song.songID)
        show(added ? loc("Sıraya eklendi: \(song.title)") : loc("Sıraya eklenemedi: \(song.title)"))
    }

    private static func same(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    // MARK: - Çalan şarkı

    /// Kapağa basınca ve boşlukta: çalan şarkıda duraklat / devam, diğerlerinde çal.
    func playOrToggle(_ song: AppleMusicSong) {
        if isCurrent(song) { NowPlaying.shared.playPause() } else { play(song) }
    }

    func isCurrent(_ song: AppleMusicSong) -> Bool {
        NowPlaying.shared.source == .appleMusic && NowPlaying.shared.trackID == song.trackID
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
