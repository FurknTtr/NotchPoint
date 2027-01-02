//
//  RecentlyOpened.swift
//  NotchPoint
//

import Foundation

/// Son açılan dosyalar: Finder'ın "Son Kullanılanlar"ıyla aynı Spotlight kuralı (son kullanım tarihi dolu
/// belge, görsel, video, arşiv…). Nereden geldiği ve hangi klasörde durduğu önemli değil.
/// İndirilip hiç açılmamış dosya burada çıkmaz; onlar için İnenler listesi var.
///
/// Sorgu sadece bu liste ekrandayken çalışır; kapanınca son liste bellekte kalır.
@Observable
final class RecentlyOpened {
    private(set) var items: [FileItem] = []
    /// Dosyaların son açılma anları.
    private(set) var dates: [URL: Date] = [:]
    private(set) var isLoading = false
    let desktop = DesktopAccess()

    @ObservationIgnored private let query = SpotlightQuery()
    @ObservationIgnored private var updateTask: Task<Void, Never>?
    @ObservationIgnored private var isRunning = false

    private let maxItems = 60

    init() {
        query.onResults = { [weak self] in self?.update(with: $0) }
    }

    func start() {
        isRunning = true
        desktop.recheckIfDenied()
        isLoading = items.isEmpty
        query.start(
            predicate: Self.predicate,
            scopes: [NSMetadataQueryUserHomeScope],
            sortedBy: "kMDItemLastUsedDate",
            // Gizli klasörler ve uygulama verileri elenince de liste dolsun.
            limit: maxItems * 5,
            live: true,
            updateDelay: .seconds(1)
        )
    }

    /// Liste ekrandaysa baştan sorgular (Masaüstü izni verilince).
    func restartIfRunning() {
        if isRunning { start() }
    }

    func stop() {
        isRunning = false
        query.stop()
        isLoading = false
    }

    static var predicate: NSPredicate {
        NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(format: "kMDItemLastUsedDate > %@", Date.distantPast as NSDate),
            NSCompoundPredicate(orPredicateWithSubpredicates: [
                NSPredicate(format: "kMDItemContentTypeTree == 'public.content'"),
                NSPredicate(format: "kMDItemContentTypeTree LIKE[cd] 'com.microsoft.*'"),
                NSPredicate(format: "kMDItemContentTypeTree == 'public.archive'"),
            ]),
        ])
    }

    /// Yollar ana iş parçacığında (ucuz) alınır; dosya bilgisi diskten arka planda okunur.
    private func update(with metadataItems: [NSMetadataItem]) {
        let opened = metadataItems.compactMap { item in
            item.fileURL.map { ($0, item.value(forAttribute: "kMDItemLastUsedDate") as? Date) }
        }
        let maxItems = maxItems

        updateTask?.cancel()
        updateTask = Task {
            let resolved = await Self.resolve(opened.map(\.0), maxItems: maxItems)
            guard !Task.isCancelled else { return }
            items = resolved
            dates = Dictionary(opened.compactMap { url, date in date.map { (url, $0) } }) { first, _ in first }
            isLoading = false
            await desktop.update(from: opened.map(\.0))
        }
    }

    @concurrent
    nonisolated private static func resolve(_ urls: [URL], maxItems: Int) async -> [FileItem] {
        urls.lazy
            .filter(FileSearch.isVisible)
            .compactMap(FileItem.init(url:))
            .filter { !$0.isDirectory }
            .prefix(maxItems)
            .map { $0 }
    }
}
