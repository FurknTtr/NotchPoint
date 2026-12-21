//
//  MusicTempo.swift
//  NotchPoint
//

import Foundation

/// Kapak rengindeki ışığın hızı (Ayarlar › Müzik › Hareketli görünüm › Hız).
enum MusicMotionSpeed: String, Codable, CaseIterable, Identifiable {
    case calm, medium, fast, dynamic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .calm: loc("Sakin")
        case .medium: loc("Orta")
        case .fast: loc("Hızlı")
        case .dynamic: loc("Dinamik")
        }
    }

    /// Orta hıza göre çarpan. Işık Orta'nın süreleriyle kurulur (güçlü ışık 4, soluk 6 sn'de gidip gelir), çarpan
    /// Core Animation'ın saatini hızlandırır. Sakin 9 / 13 sn, Hızlı 2,5 / 4 sn (kullanıcının denediği değerler).
    var fixedRate: Double? {
        switch self {
        case .calm: 4.0 / 9
        case .medium: 1
        case .fast: 4.0 / 2.5
        case .dynamic: nil
        }
    }
}

/// Işığın o anki hız çarpanı. Dinamik'te zamanlı sözlerden hesaplanır: çalan yerin çevresinde saniyede kaç
/// kelime söylendiğine bakılır (satırın kelimeleri / bir sonraki satıra kadar geçen süre); sözler hızlandıkça ışık
/// hızlanır, şarkının sözsüz yerlerinde sakinleşir. Satır sıklığına bakmak denendi, şarkıları birbirinden pek
/// ayırmadı (hepsi 4–5 sn'de bir satır); kelime hızı daha çok ayırıyor. Sözler şarkının temposunu değil
/// söyleyişin hızını anlatır: vokali yavaş, müziği hızlı şarkılar (ör. Muse – Sunburn) yavaş kalır.
///
/// - Sözler gelene kadar (tampon) ve zamanlı sözü olmayan şarkıda Orta.
/// - Sözler yalnızca Hareketli görünüm açık ve hız Dinamik iken, şarkı değişince arka planda yüklenir; yoksa
///   eskisi gibi sadece Sözler paneli açılınca.
/// - Hesap yalnızca ışık ekrandayken, saniyede bir yapılır (birkaç satıra bakmak; yükü yok denecek kadar az).
@Observable
final class MusicTempo {
    static let shared = MusicTempo()

    /// Orta'ya göre çarpan (1 = Orta).
    private(set) var rate: Double = 1

    /// Alt / üst sınır: en yavaş Sakin'den biraz yavaş, en hızlı Hızlı'dan daha hızlı (güçlü ışık ~1,8 sn).
    private let slowest = 0.4
    private let fastest = 2.2
    /// Saniyede bu kadar kelime söyleniyorsa Orta hız (ölçülen 7 şarkının ortası ~1,1).
    private let mediumWordsPerSecond = 1.1
    /// Bundan uzun boşluk sözsüz bölüm sayılır.
    private let instrumentalGap = 9.0

    @ObservationIgnored private var visibleCount = 0
    @ObservationIgnored private var loop: Task<Void, Never>?

    private init() {}

    private var settings: AppSettings { .shared }
    private var isDynamic: Bool { settings.musicMotion && settings.musicMotionSpeed == .dynamic }

    /// Şarkı değişince (`NowPlaying`): Dinamik seçiliyse sözler panel kapalıyken de yüklenir.
    func trackDidChange() {
        if isDynamic { LyricsStore.shared.load(for: .shared) }
        if visibleCount > 0 { refresh() }
    }

    /// Işık ekrana gelince / gidince (`MusicBackdrop`).
    func lightAppeared() {
        visibleCount += 1
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func lightDisappeared() {
        visibleCount = max(visibleCount - 1, 0)
        guard visibleCount == 0 else { return }
        loop?.cancel()
        loop = nil
    }

    private func refresh() {
        let newRate = currentRate()
        // Küçük oynamalar ışığı sarsmasın.
        if abs(newRate - rate) > 0.08 { rate = newRate }
    }

    private func currentRate() -> Double {
        if let fixed = settings.musicMotionSpeed.fixedRate { return fixed }
        let nowPlaying = NowPlaying.shared
        // Seçim sonradan Dinamik yapıldıysa sözler burada istenir (yüklüyse bir şey yapmaz).
        LyricsStore.shared.load(for: nowPlaying)
        guard case .loaded(let lyrics) = LyricsStore.shared.state, lyrics.isSynced else { return 1 }
        return localRate(in: lyrics.synced, at: nowPlaying.position(at: .now))
    }

    /// Çalan satırın çevresindeki birkaç satırda saniyedeki kelime: hızlı akan kısımda coşar, yavaşta yavaşlar.
    private func localRate(in lines: [Lyrics.Line], at position: Double) -> Double {
        let current = lines.lastIndex { $0.time <= position }
        let next = current.map { $0 + 1 } ?? 0
        // Sözsüz yer: şarkının girişi, uzun ara ya da son satırdan sonrası.
        guard next < lines.count, lines[next].time - position < instrumentalGap else { return slowest }

        let start = max((current ?? 0) - 1, 0)
        let window = lines[start..<min(start + 6, lines.count)]
        var words = 0
        var seconds = 0.0
        for (line, next) in zip(window, window.dropFirst()) {
            let gap = next.time - line.time
            guard gap > 0.3, gap < instrumentalGap else { continue }
            words += line.text.split(whereSeparator: \.isWhitespace).count
            seconds += gap
        }
        guard seconds > 0 else { return 1 }
        return min(max(Double(words) / seconds / mediumWordsPerSecond, slowest), fastest)
    }
}
