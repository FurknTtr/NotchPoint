//
//  RecentDownloads.swift
//  NotchPoint
//

import Foundation

/// İndirilenler (ve tüm alt klasörleri) içindeki en son indirilen dosyalar.
///
/// Sıralama dosyanın gerçek indirilme tarihine (`kMDItemDownloadedDate`) göre yapılır.
/// Bu tarih dosyanın kendisinde saklandığı için MyFileOrganizer dosyayı alt klasöre
/// taşısa da değişmez. `kMDItemDateAdded` ise taşınınca güncellendiğinden yalnızca
/// indirilme tarihi yazmayan kaynaklar (ör. WhatsApp) için yedek olarak kullanılır.
///
/// "İndirilmiş" sayılma kuralı (webden inenler):
/// - `kMDItemWhereFroms` dolu (tarayıcı kaynak adresini yazmış), veya
/// - macOS karantina etiketinde indirme olayı numarası var. Gemini/ChatGPT gibi sayfa içinde
///   üretilen (`blob:`) görsellerde kaynak adres olmaz ama bu numara olur. Zip'ten çıkan
///   dosyalar ve WhatsApp gibi uygulamaların kaydettikleri bu numarayı taşımaz.
///
/// Performans:
/// - Karantina etiketi Spotlight'ta aranamadığı için adaylar geniş alınır, etiketler
///   ana iş parçacığı dışında okunur.
/// - Canlı güncellemeler biriktirilir; panel kapalıyken hiç işlenmez, açılınca bir kez işlenir.
@Observable
final class RecentDownloads {
    private(set) var items: [FileItem] = []
    /// Dosyaların gerçek indirilme anları.
    private(set) var dates: [URL: Date] = [:]
    let seen = SeenDownloads()

    @ObservationIgnored private let query = SpotlightQuery()
    /// Görünmezken gelen son sonuçlar; görünür olunca işlenir.
    @ObservationIgnored private var pendingResults: [NSMetadataItem]?
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var updateTask: Task<Void, Never>?
    /// Yeşil noktaların 20 dk süresi dolunca artar (görünüm yenilensin).
    private var expiryTick = 0
    @ObservationIgnored private let expiryTimer = NewMark.Timer()
    /// Bilinen dosyalar; ilk sonuçlar doldurur, sonra gelen yeni yollar indirme adayıdır.
    @ObservationIgnored private var knownURLs: Set<URL>?

    /// Panel kapalıyken de yeni bir indirme bitince çağrılır (çentik Dosyalar'dan açılsın diye).
    @ObservationIgnored var onNewDownload: (() -> Void)?

    private let maxItems = 40
    private let lookbackDays = 30

    init() {
        query.onResults = { [weak self] metadataItems in
            self?.receive(metadataItems)
        }
    }

    /// İlk kez başlatılması İndirilenler izni penceresini açar (sorgunun kapsamı İndirilenler; ölçüldü, açılışı da
    /// cevap gelene kadar bekletiyordu). Bu yüzden ilk seferde Dosyalar açılınca başlar (`FilesBrowser`).
    private(set) var isStarted = false

    func start() {
        guard !isStarted else { return }
        isStarted = true
        let since = Calendar.current.date(byAdding: .day, value: -lookbackDays, to: .now) ?? .distantPast

        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSCompoundPredicate(orPredicateWithSubpredicates: [
                NSPredicate(format: "kMDItemDownloadedDate >= %@", since as NSDate),
                NSPredicate(format: "kMDItemDateAdded >= %@", since as NSDate),
            ]),
            NSPredicate(format: "kMDItemContentType != %@", "public.folder"),
        ])

        // Sıralamayı Spotlight'a bırakmıyoruz (indirilme tarihi liste tipinde bir alan);
        // adayları toplayıp aşağıda kendimiz sıralıyoruz.
        query.start(
            predicate: predicate,
            scopes: [FileLocations.downloads],
            sortedBy: "kMDItemDateAdded",
            limit: 1000,
            live: true,
            updateDelay: .seconds(1.5)
        )
    }

    // MARK: - Yeni inenler

    func isNew(_ item: FileItem) -> Bool {
        _ = expiryTick
        guard let date = dates[item.url] else { return false }
        return seen.isNew(date) && NewMark.isFresh(since: date)
    }

    private func scheduleExpiry() {
        expiryTimer.schedule(earliest: dates.values.filter(seen.isNew)) { [weak self] in
            self?.expiryTick += 1
            self?.scheduleExpiry()
        }
    }

    var newCount: Int { items.count(where: isNew) }

    /// Dosya açıldı, sürüklendi veya önizlendi. Hangi listeden olursa olsun; inen bir dosya değilse etkisiz.
    func markSeen(_ url: URL) {
        if let date = dates[url] { seen.markSeen(date) }
    }

    /// Dosyalar sekmesi görünür olunca `true`, kaybolunca `false`.
    func setVisible(_ visible: Bool) {
        isVisible = visible
        if visible, let pending = pendingResults {
            pendingResults = nil
            update(with: pending)
        }
    }

    private func receive(_ metadataItems: [NSMetadataItem]) {
        detectNewDownloads(in: metadataItems)
        if isVisible {
            update(with: metadataItems)
        } else {
            pendingResults = metadataItems
        }
    }

    /// Listeye yeni giren yollara bakar (genelde bir iki dosya; liste görünmese de ucuz).
    /// Eski bir dosyanın buraya taşınması sayılmaz: indirme anı son 10 dakikada olmalı.
    private func detectNewDownloads(in metadataItems: [NSMetadataItem]) {
        let urls = Set(metadataItems.compactMap(\.fileURL))
        defer { knownURLs = urls }
        guard let known = knownURLs else { return }
        let fresh = metadataItems
            .filter { $0.fileURL.map { !known.contains($0) } ?? false }
            .compactMap(Candidate.init(item:))
        guard !fresh.isEmpty else { return }
        Task {
            if await Self.containsFreshDownload(fresh) { onNewDownload?() }
        }
    }

    @concurrent
    nonisolated private static func containsFreshDownload(_ candidates: [Candidate]) async -> Bool {
        // Tarayıcıların inmekte olan yarım dosyaları (Chrome, Safari, Firefox).
        let partial: Set<String> = ["crdownload", "download", "part"]
        let recent = Date.now.addingTimeInterval(-10 * 60)
        return candidates.contains { candidate in
            guard !partial.contains(candidate.url.pathExtension.lowercased()),
                  let date = candidate.downloadDate() else { return false }
            return max(date, candidate.dateAdded ?? .distantPast) >= recent
        }
    }

    /// Spotlight değerleri ana iş parçacığında (bellekten, ucuz) okunur;
    /// karantina etiketleri ve dosya bilgisi diskten arka planda.
    private func update(with metadataItems: [NSMetadataItem]) {
        let since = Calendar.current.date(byAdding: .day, value: -lookbackDays, to: .now) ?? .distantPast
        let candidates = metadataItems.compactMap(Candidate.init(item:))
        let maxItems = maxItems

        updateTask?.cancel()
        updateTask = Task {
            let resolved = await Self.resolve(candidates, since: since, maxItems: maxItems)
            guard !Task.isCancelled else { return }
            items = resolved.map(\.file)
            dates = Dictionary(resolved.map { ($0.file.url, $0.date) }) { first, _ in first }
            scheduleExpiry()
        }
    }

    @concurrent
    nonisolated private static func resolve(_ candidates: [Candidate], since: Date, maxItems: Int) async -> [(file: FileItem, date: Date)] {
        candidates
            .compactMap { candidate -> (url: URL, date: Date)? in
                guard let date = candidate.downloadDate(), date >= since else { return nil }
                return (candidate.url, date)
            }
            .sorted { $0.date > $1.date }
            .lazy
            .compactMap { entry in FileItem(url: entry.url).map { (file: $0, date: entry.date) } }
            .filter { !$0.file.isDirectory }
            .prefix(maxItems)
            .map { $0 }
    }
}

/// Spotlight sonucundan gereken alanlar (arka plana taşınabilir hâlde).
nonisolated private struct Candidate: Sendable {
    let url: URL
    let downloadedDate: Date?
    let hasWhereFroms: Bool
    let dateAdded: Date?

    @MainActor
    init?(item: NSMetadataItem) {
        guard let url = item.fileURL else { return nil }
        self.url = url

        let downloaded = item.value(forAttribute: "kMDItemDownloadedDate")
        downloadedDate = (downloaded as? [Date])?.max() ?? downloaded as? Date
        hasWhereFroms = item.value(forAttribute: "kMDItemWhereFroms") != nil
        dateAdded = item.value(forAttribute: "kMDItemDateAdded") as? Date
    }

    /// Gerçek indirilme tarihi; webden inmemişse `nil`.
    /// 1. Tarayıcının yazdığı indirme tarihi
    /// 2. Karantina etiketindeki indirme anı (indirme olayı numarası varsa; taşınınca da değişmez)
    /// 3. Kaynak adres biliniyorsa klasöre eklenme tarihi
    func downloadDate() -> Date? {
        if let downloadedDate { return downloadedDate }
        if let quarantine = Quarantine(url: url), quarantine.isDownloadEvent { return quarantine.date }
        return hasWhereFroms ? dateAdded : nil
    }
}

/// macOS karantina etiketi (`com.apple.quarantine`): "bayraklar;zaman(hex);uygulama;olay-numarası".
/// Olay numarası yalnızca gerçek bir indirmede yazılır; zip'ten çıkan dosyalar etiketi
/// numarasız miras alır.
nonisolated private struct Quarantine {
    let date: Date
    let agent: String
    let eventID: String

    var isDownloadEvent: Bool { !eventID.isEmpty }

    init?(url: URL) {
        let path = url.path(percentEncoded: false)
        let name = "com.apple.quarantine"

        let size = getxattr(path, name, nil, 0, 0, 0)
        guard size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard getxattr(path, name, &buffer, size, 0, 0) == size,
              let value = String(bytes: buffer, encoding: .utf8)
        else { return nil }

        let fields = value.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
        guard fields.count >= 2, let seconds = UInt64(fields[1], radix: 16) else { return nil }

        date = Date(timeIntervalSince1970: TimeInterval(seconds))
        agent = fields.count > 2 ? fields[2] : ""
        eventID = fields.count > 3 ? fields[3].trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }
}
