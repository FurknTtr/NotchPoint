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
/// hızlanır. Sözsüz yerlerde (giriş, ♪ işaretli aralar, uzun boşluklar) şarkının sözlü kısımlarının ortalama
/// hızında akar: ara sessiz de olabilir, solo da; hangisi olduğunu bilmiyoruz. ♪ satırları sayılmaz (ne kelime
/// ne süre); ♪ şarkıcının sustuğu anı gösterdiği için önceki satırın bitişi de doğru çıkar. Satır sıklığına bakmak denendi, şarkıları birbirinden pek
/// ayırmadı (hepsi 4–5 sn'de bir satır); kelime hızı daha çok ayırıyor. Sözler şarkının temposunu değil
/// söyleyişin hızını anlatır: vokali yavaş, müziği hızlı şarkılar (ör. Muse – Sunburn) yavaş kalır.
///
/// - Deezer'da şarkının BPM'i varsa genel hız ondan gelir (120 BPM = Orta), sözler sadece şarkı içindeki
///   dalgalanmayı verir (o anki söz hızı / şarkının ortalaması, en fazla ±%60). Sözler ile BPM'in pek ilgisi yok
///   (40 şarkıda ölçüldü): vokali yavaş ama müziği hızlı şarkılar (Sunburn) BPM ile hızlı akar. BPM yoksa sadece sözler.
/// - Sözler gelene kadar (tampon) ve zamanlı sözü olmayan şarkıda BPM varsa onun hızı, yoksa Orta.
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

    /// Şarkının sözlü kısımlarının ortalama hızı (şarkı başına bir kez hesaplanır).
    @ObservationIgnored private var songAverage: (trackID: String, rate: Double)?
    /// Deezer'dan gelen BPM (şarkı başına bir kez sorulur; `nil`: yok ya da henüz gelmedi).
    @ObservationIgnored private var songBPM: (trackID: String, bpm: Double?)?
    /// Şarkı içindeki dalgalanma, şarkının genel hızının en fazla bu kadar katı / bu kadar altı.
    private let swing = (low: 0.6, high: 1.6)
    /// Bu BPM Orta hız.
    private let mediumBPM = 120.0
    @ObservationIgnored private var visibleCount = 0
    @ObservationIgnored private var loop: Task<Void, Never>?

    private init() {}

    private var settings: AppSettings { .shared }
    private var isDynamic: Bool { settings.musicMotion && settings.musicMotionSpeed == .dynamic }

    /// Şarkı değişince (`NowPlaying`): Dinamik seçiliyse sözler panel kapalıyken de yüklenir.
    func trackDidChange() {
        if isDynamic {
            LyricsStore.shared.load(for: .shared)
            requestBPM()
        }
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
        // Seçim sonradan Dinamik yapıldıysa sözler ve BPM burada istenir (varsa bir şey yapmaz).
        LyricsStore.shared.load(for: nowPlaying)
        requestBPM()
        guard let trackID = nowPlaying.trackID else { return 1 }
        let base = songBPM?.trackID == trackID ? songBPM?.bpm.map(bpmRate) : nil

        guard case .loaded(let lyrics) = LyricsStore.shared.state, lyrics.isSynced else { return base ?? 1 }
        if songAverage?.trackID != trackID {
            songAverage = (trackID, rate(of: lyrics.synced[...]) ?? 1)
        }
        let average = songAverage?.rate ?? 1
        let local = localRate(in: lyrics.synced, at: nowPlaying.position(at: .now), average: average)
        guard let base else { return local }
        let wave = min(max(local / average, swing.low), swing.high)
        return clamped(base * wave)
    }

    private func bpmRate(_ bpm: Double) -> Double {
        clamped(bpm / mediumBPM)
    }

    private func clamped(_ rate: Double) -> Double {
        min(max(rate, slowest), fastest)
    }

    /// Çalan şarkının BPM'ini bir kez sorar (önbellekte varsa hemen gelir).
    private func requestBPM() {
        let nowPlaying = NowPlaying.shared
        guard isDynamic, nowPlaying.hasTrack, let trackID = nowPlaying.trackID, songBPM?.trackID != trackID else { return }
        songBPM = (trackID, nil)
        let (title, artist) = (nowPlaying.title, nowPlaying.artist)
        Task {
            let bpm = await DeezerBPM.bpm(title: title, artist: artist)
            guard self.songBPM?.trackID == trackID else { return }
            self.songBPM = (trackID, bpm)
            if self.visibleCount > 0 { self.refresh() }
        }
    }

    /// Satırlarda saniyede söylenen kelimenin Orta'ya göre çarpanı; ♪ satırları ve uzun boşluklar sayılmaz.
    private func rate(of lines: ArraySlice<Lyrics.Line>) -> Double? {
        var words = 0
        var seconds = 0.0
        for (line, next) in zip(lines, lines.dropFirst()) {
            let gap = next.time - line.time
            guard !Self.isInstrumental(line), gap > 0.3, gap < instrumentalGap else { continue }
            words += line.text.split(whereSeparator: \.isWhitespace).count
            seconds += gap
        }
        guard seconds > 0 else { return nil }
        return clamped(Double(words) / seconds / mediumWordsPerSecond)
    }

    /// LRCLIB'deki boş satırlar (`Lyrics.parseLRC` onları ♪ yapar): sözsüz ara.
    private static func isInstrumental(_ line: Lyrics.Line) -> Bool {
        line.text == "♪"
    }

    /// Çalan satırın çevresindeki birkaç satırda saniyedeki kelime: hızlı akan kısımda coşar, yavaşta yavaşlar.
    private func localRate(in lines: [Lyrics.Line], at position: Double, average: Double) -> Double {
        let current = lines.lastIndex { $0.time <= position }
        let next = current.map { $0 + 1 } ?? 0
        // Sözsüz yer: şarkının girişi, ♪ arası, uzun boşluk ya da son satırdan sonrası.
        guard next < lines.count, lines[next].time - position < instrumentalGap,
              current.map({ !Self.isInstrumental(lines[$0]) }) ?? true else { return average }

        let start = max((current ?? 0) - 1, 0)
        return rate(of: lines[start..<min(start + 6, lines.count)]) ?? average
    }
}
