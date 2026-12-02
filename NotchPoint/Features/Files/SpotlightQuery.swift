//
//  SpotlightQuery.swift
//  NotchPoint
//

import Foundation

/// `NSMetadataQuery` (Spotlight) sarmalayıcı. Klasörleri kendimiz taramak yerine Spotlight
/// indeksini kullanır; node_modules gibi devasa alt klasörlerde bile anında sonuç verir.
final class SpotlightQuery {
    /// Sonuçlar toplandığında (canlı sorguda her güncellemede) çağrılır.
    var onResults: (([NSMetadataItem]) -> Void)?

    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var isLive = false
    private var limit = 100
    private var updateDelay: Duration?
    private var updateTask: Task<Void, Never>?

    /// - Parameters:
    ///   - limit: En fazla kaç ham sonuç okunacağı.
    ///   - live: `true` ise sorgu açık kalır ve klasör değiştikçe sonuçlar güncellenir.
    ///   - scopes: Klasör URL'leri veya `NSMetadataQueryUserHomeScope` gibi kapsam sabitleri.
    ///   - updateDelay: Canlı sorguda art arda gelen güncellemeler bu süre biriktirilip tek
    ///     seferde işlenir (ör. zip açılırken saniyede onlarca bildirim gelebilir).
    func start(
        predicate: NSPredicate,
        scopes: [Any],
        sortedBy sortKey: String,
        limit: Int,
        live: Bool,
        updateDelay: Duration? = nil
    ) {
        stop()

        let query = NSMetadataQuery()
        query.predicate = predicate
        query.searchScopes = scopes
        query.sortDescriptors = [NSSortDescriptor(key: sortKey, ascending: false)]
        query.operationQueue = .main
        self.limit = limit
        self.isLive = live
        self.updateDelay = updateDelay

        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.publishResults() }
            },
            center.addObserver(forName: .NSMetadataQueryDidUpdate, object: query, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleUpdate() }
            },
        ]

        self.query = query
        query.start()
    }

    func stop() {
        updateTask?.cancel()
        updateTask = nil
        query?.stop()
        query = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    private func scheduleUpdate() {
        guard let updateDelay else {
            publishResults()
            return
        }
        updateTask?.cancel()
        updateTask = Task { [weak self] in
            try? await Task.sleep(for: updateDelay)
            guard !Task.isCancelled else { return }
            self?.publishResults()
        }
    }

    private func publishResults() {
        guard let query else { return }

        query.disableUpdates()
        let items = (0..<min(query.resultCount, limit)).compactMap { query.result(at: $0) as? NSMetadataItem }
        query.enableUpdates()

        if !isLive { stop() }
        onResults?(items)
    }
}

extension NSMetadataItem {
    var fileURL: URL? {
        (value(forAttribute: NSMetadataItemPathKey) as? String).map { URL(filePath: $0) }
    }
}
