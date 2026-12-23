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
/// hece söylendiğine bakılır (satırın heceleri / bir sonraki satıra kadar geçen süre, `Syllables`); sözler hızlandıkça
/// ışık hızlanır. 2 hece/sn Orta (2026-12-23, 45 şarkının sözlü kısımlarının ortancası 2,09; Türkçe 1,99, İngilizce
/// 2,09): Haberin Yok Ölüyorum 1,1, Bu Akşam 1,9, Lose Yourself 4,2. BPM yoksa sözsüz yerlerde (giriş, ♪ işaretli aralar, uzun boşluklar) şarkının sözlü kısımlarının ortalama
/// hızında akar: ara sessiz de olabilir, solo da; hangisi olduğunu bilmiyoruz. ♪ satırları sayılmaz (ne kelime
/// ne süre); ♪ şarkıcının sustuğu anı gösterdiği için önceki satırın bitişi de doğru çıkar. Satır sıklığına bakmak denendi, şarkıları birbirinden pek
/// ayırmadı (hepsi 4–5 sn'de bir satır); söz hızı daha çok ayırıyor. Sözler şarkının temposunu değil
/// söyleyişin hızını anlatır: vokali yavaş, müziği hızlı şarkılar (ör. Muse – Sunburn) yavaş kalır.
///
/// - Şarkının BPM'i varsa (ReccoBeats'ten, gelmezse Deezer'dan; sırası `bpm(title:artist:duration:trackID:)`'de) sözsüz
///   yerde ışık BPM'in hızında akar (120 BPM = Orta), sözlü yerde BPM'in hızı söz hızıyla çarpılır (o anki hece/sn ÷ 2).
///   Şarkının kendi ortalamasına bölünmez: öyle yapılınca her şarkı ortalamada BPM'de kalıyordu; Haberin Yok Ölüyorum'da
///   (128 BPM) müzik arada coşuyor ama söz girince ağırlaşıyor, ışık bunu göstermiyordu. Sözler ile BPM'in pek ilgisi
///   yok (40 şarkıda ölçüldü). BPM yoksa sadece sözler.
/// - Söz doluluğu (şarkının ne kadarı söylenerek geçiyor: sözlü satırların süresi ÷ şarkının süresi) sözlü yerdeki
///   çarpanın etkisini ayarlar: çarpan = 1 + (hece/sn ÷ 2 − 1) × doluluk. Baştan sona söz olan şarkıda (Believer ~%93)
///   söz ışığı tam sürükler; müziği ağır basan şarkıda (Seven Nation Army ~%48) yarı yarıya, gerisi BPM'in hızı.
///   Deneme (2026-12-23): yoğunluk "karışım" gibi düşünülünce çıktı (yayvan hız = sesli hız × doluluk).
/// - Sözler gelene kadar (tampon) ve zamanlı sözü olmayan şarkıda BPM varsa onun hızı, yoksa Orta.
/// - Sözler yalnızca Hareketli görünüm açık ve hız Dinamik iken, şarkı değişince arka planda yüklenir; yoksa
///   eskisi gibi sadece Sözler paneli açılınca.
/// - Hesap yalnızca ışık ekrandayken, saniyede bir yapılır (birkaç satıra bakmak; yükü yok denecek kadar az).
@Observable
final class MusicTempo {
    static let shared = MusicTempo()

    /// Orta'ya göre çarpan (1 = Orta).
    private(set) var rate: Double = 1
    /// Çalan şarkının söz doluluğu (0–1); zamanlı sözü yoksa ya da henüz gelmediyse `nil`.
    private(set) var vocalFill: Double?
    /// GEÇİCİ (deneme için, kaldırılacak): doluluk hesaba katılmasaydı ışığın hızı; Müzik sekmesindeki etiket gösterir.
    private(set) var rateWithoutFill: Double = 1

    /// Alt / üst sınır: en yavaş Sakin'den biraz yavaş, en hızlı Hızlı'dan daha hızlı (güçlü ışık ~1,3 sn).
    /// Üst sınır önce 2,2'ydi (~1,8 sn): rap'te sözlü yerin çoğu ona dayanıyordu (Lose Yourself'te 93 satırın 89'u),
    /// satırlar arası fark görünmüyordu. 3,0 deneniyor (2026-12-23).
    private let slowest = 0.4
    private let fastest = 3.0
    /// Saniyede bu kadar hece söyleniyorsa Orta hız (45 şarkının sözlü kısımlarının ortancası 2,09).
    private let mediumSyllablesPerSecond = 2.0
    /// Bir satırın en fazla bu kadarı sözlü sayılır; satır (sonraki satıra kadar) daha uzunsa kalanı sözsüz.
    /// Önceden 9 sn'den uzun satır tamamen sözsüz sayılıyordu: en ağır anlar, uzatılan satırlar, ışığı müziğin hızına
    /// çıkarıyordu (Paramparça'da 11,5 sn'lik "paramparça" uzatması). Artık ilk 9 sn'si sözlü: 8,9 sn'lik satır ile
    /// 9,1 sn'lik satır arasında uçurum yok.
    private let longestLine = 9.0

    /// Şarkının sözlü kısımlarının ortalama hızı, dili ve söz doluluğu (şarkı başına bir kez hesaplanır).
    @ObservationIgnored private var songAverage: (trackID: String, rate: Double, isEnglish: Bool, fill: Double?)?
    /// ReccoBeats'ten ya da Deezer'dan gelen BPM ve (sadece ReccoBeats'te) enerji; şarkı başına bir kez sorulur
    /// (`nil`: yok ya da henüz gelmedi).
    @ObservationIgnored private var songBPM: (trackID: String, tempo: ReccoBeatsBPM.Tempo?)?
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
        // Eşik yok: önceden 0,08'den küçük değişiklikler uygulanmıyordu, satırdan satıra farkı yutuyordu. Hız değişince
        // ışık yerinden atlamaz, sadece akışı hızlanır / yavaşlar (`MusicBackdrop`); hız satır içinde sabit.
        let (newRate, withoutFill) = currentRate()
        if newRate != rate { rate = newRate }
        if withoutFill != rateWithoutFill { rateWithoutFill = withoutFill }
    }

    /// Işığın hızı ve (GEÇİCİ) doluluk katılmasaydı olacak hızı.
    private func currentRate() -> (rate: Double, withoutFill: Double) {
        if let fixed = settings.musicMotionSpeed.fixedRate { return (fixed, fixed) }
        let nowPlaying = NowPlaying.shared
        // Seçim sonradan Dinamik yapıldıysa sözler ve BPM burada istenir (varsa bir şey yapmaz).
        LyricsStore.shared.load(for: nowPlaying)
        requestBPM()
        guard let trackID = nowPlaying.trackID else { return (1, 1) }
        let base = songBPM?.trackID == trackID ? songBPM?.tempo.map(bpmRate) : nil
        if songAverage?.trackID != trackID, vocalFill != nil { vocalFill = nil }

        guard case .loaded(let lyrics) = LyricsStore.shared.state, lyrics.isSynced else { return (base ?? 1, base ?? 1) }
        if songAverage?.trackID != trackID {
            let isEnglish = Syllables.isEnglish(lyrics.synced.filter { !Self.isInstrumental($0) }.map(\.text))
            let fill = vocalFill(of: lyrics.synced, duration: nowPlaying.duration)
            songAverage = (trackID, rate(of: lyrics.synced[...], isEnglish: isEnglish) ?? 1, isEnglish, fill)
            vocalFill = fill
        }
        let average = songAverage?.rate ?? 1
        let local = localRate(in: lyrics.synced, at: nowPlaying.position(at: .now), isEnglish: songAverage?.isEnglish ?? false)
        // Sözsüz yerde BPM'in hızı (BPM yoksa şarkının ortalama söz hızı), sözlü yerde ikisinin çarpımı; söz
        // çarpanının etkisi doluluk kadar.
        guard let base else { return (local ?? average, local ?? average) }
        guard let local else { return (base, base) }
        let fill = songAverage?.fill ?? 1
        return (clamped(base * (1 + (local - 1) * fill)), clamped(base * local))
    }

    /// BPM'in hızı (120 = Orta), enerjiyle yükseltilir ya da düşürülür: enerji 0–1, 0,5'in üstü / altı kadar yüzde
    /// (0,85 → %35 hızlı, 0,3 → %20 yavaş; en fazla ±%50). Sözü yavaş akan ama müziği coşan şarkılar (I Like The Way:
    /// 128 BPM, enerji 0,85, söz 1,7 hece/sn) sözlü yerde BPM'in altına düşüyordu. Sözsüz yerlere de etki eder: enerji
    /// sesten, sözlere bakmıyor. Enerjisi yoksa (BPM Deezer'dan geldiyse) sadece BPM.
    private func bpmRate(_ tempo: ReccoBeatsBPM.Tempo) -> Double {
        let energy = tempo.energy.map { 1 + (min(max($0, 0), 1) - 0.5) } ?? 1
        return clamped(tempo.bpm / mediumBPM * energy)
    }

    private func clamped(_ rate: Double) -> Double {
        min(max(rate, slowest), fastest)
    }

    /// Çalan şarkının BPM'ini bir kez sorar (önbellekte varsa hemen gelir).
    private func requestBPM() {
        let nowPlaying = NowPlaying.shared
        guard isDynamic, nowPlaying.hasTrack, let trackID = nowPlaying.trackID, songBPM?.trackID != trackID else { return }
        songBPM = (trackID, nil)
        let (title, artist, duration) = (nowPlaying.title, nowPlaying.artist, nowPlaying.duration)
        Task {
            let bpm = await Self.bpm(title: title, artist: artist, duration: duration, trackID: trackID)
            guard self.songBPM?.trackID == trackID else { return }
            self.songBPM = (trackID, bpm)
            if self.visibleCount > 0 { self.refresh() }
        }
    }

    /// BPM'in sırası: Spotify'da çalıyorsa ReccoBeats'e Spotify kimliğiyle; olmazsa (ya da Apple Music'te) Deezer'da
    /// şarkı bulunur, ReccoBeats'e onun ISRC'siyle sorulur; oradan da gelmezse Deezer'ın kendi BPM'i.
    private static func bpm(title: String, artist: String, duration: Double, trackID: String) async -> ReccoBeatsBPM.Tempo? {
        if let spotifyID = ReccoBeatsBPM.spotifyID(from: trackID),
           let tempo = await ReccoBeatsBPM.tempo(spotifyID: spotifyID) {
            return tempo
        }
        guard let track = await DeezerBPM.track(title: title, artist: artist, duration: duration) else { return nil }
        if let isrc = track.isrc, let tempo = await ReccoBeatsBPM.tempo(isrc: isrc, artist: artist) { return tempo }
        return track.bpm.map { ReccoBeatsBPM.Tempo(bpm: $0, energy: nil) }
    }

    /// Satırlarda saniyede söylenen hecenin Orta'ya göre çarpanı; ♪ satırları ve uzun boşluklar sayılmaz.
    private func rate(of lines: ArraySlice<Lyrics.Line>, isEnglish: Bool) -> Double? {
        var syllables = 0
        var seconds = 0.0
        for (line, next) in zip(lines, lines.dropFirst()) {
            let gap = next.time - line.time
            guard !Self.isInstrumental(line), gap > 0.3 else { continue }
            syllables += Syllables.count(in: line.text, isEnglish: isEnglish)
            seconds += min(gap, longestLine)
        }
        guard seconds > 0 else { return nil }
        return clamped(Double(syllables) / seconds / mediumSyllablesPerSecond)
    }

    /// Sözlü satırların süresi ÷ şarkının süresi (♪ ve 0,3 sn'den kısa satırlar sayılmaz, uzun satırın en fazla 9 sn'si; `rate(of:)` gibi).
    private func vocalFill(of lines: [Lyrics.Line], duration: Double) -> Double? {
        guard duration > 0 else { return nil }
        var seconds = 0.0
        for (line, next) in zip(lines, lines.dropFirst()) {
            let gap = next.time - line.time
            guard !Self.isInstrumental(line), gap > 0.3 else { continue }
            seconds += min(gap, longestLine)
        }
        return min(seconds / duration, 1)
    }

    /// LRCLIB'deki boş satırlar (`Lyrics.parseLRC` onları ♪ yapar): sözsüz ara.
    private static func isInstrumental(_ line: Lyrics.Line) -> Bool {
        line.text == "♪"
    }

    /// Çalan satır ve sonrakinde saniyedeki hece (iki satırın heceleri ÷ iki satırın süresi): hızlı akan yerde
    /// coşar, yavaşta yavaşlar. Sözsüz yerde `nil`; sonraki satır ♪ ise sadece çalan satır.
    /// - Önceden önceki ve sonraki 4 satırın ortalamasıydı: düzgün akan şarkılarda satırdan satıra farkı siliyordu
    ///   (Haberin Yok Ölüyorum'da satırlar ×0,51–0,61, pencereyle hep ~0,56).
    /// - Tek satır denendi: kısa satırda fırlıyor (Bu Akşam'da 0,4 sn'lik "İçerim ben" ×0,59 → ×2,2), sonunda susulan
    ///   satırda çöküyor (Lose Yourself'te "Look" ×0,4). İki satır hem geçişi kademeli yapar hem bunları tamponlar.
    private func localRate(in lines: [Lyrics.Line], at position: Double, isEnglish: Bool) -> Double? {
        // Sözsüz yer: şarkının girişi, ♪ arası, uzun satırın 9 sn'den sonrası ya da son satırdan sonrası.
        guard let current = lines.lastIndex(where: { $0.time <= position }), !Self.isInstrumental(lines[current]),
              current + 1 < lines.count, position - lines[current].time < longestLine else { return nil }
        let next = current + 1
        // Satırın süresi sonraki satırın başına kadar (en fazla 9 sn): iki satır için onun da sonrakine kadar.
        return rate(of: lines[current...min(next + 1, lines.count - 1)], isEnglish: isEnglish)
    }
}
