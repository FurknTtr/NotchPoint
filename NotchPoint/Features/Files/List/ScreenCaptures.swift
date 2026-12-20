//
//  ScreenCaptures.swift
//  NotchPoint
//

import Foundation

/// Yeni ekran görüntüsü ve ekran kaydı (çentik Dosyalar › Son kullanılanlar'dan açılsın diye).
///
/// macOS bunları dosyanın kendisinde işaretliyor (`kMDItemIsScreenCapture`, `kMDItemIsScreenRecording`);
/// kaydedildikleri klasör ne olursa olsun Spotlight'tan bulunur. Sorgu yalnızca uygulama açıldıktan sonra
/// oluşan dosyalara bakar, sonuç listesi küçük kalır. Uygulama verileri (`~/Library`, ör. WhatsApp'ın
/// geçici kopyaları) sayılmaz. Panoya alınan ekran görüntüsü dosya olmaz; o zaten kopyalama sayılıyor.
final class ScreenCaptures {
    var onNewCapture: (() -> Void)?

    private let query = SpotlightQuery()
    private var knownURLs: Set<URL> = []

    init() {
        query.onResults = { [weak self] in self?.receive($0) }
    }

    func start() {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(format: "kMDItemFSCreationDate >= %@", Date.now as NSDate),
            NSCompoundPredicate(orPredicateWithSubpredicates: [
                NSPredicate(format: "kMDItemIsScreenCapture == 1"),
                NSPredicate(format: "kMDItemIsScreenRecording == 1"),
            ]),
        ])
        query.start(
            predicate: predicate,
            scopes: [NSMetadataQueryUserHomeScope],
            sortedBy: "kMDItemFSCreationDate",
            limit: 200,
            live: true,
            updateDelay: .seconds(1)
        )
    }

    private func receive(_ metadataItems: [NSMetadataItem]) {
        let library = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library").normalizedPath
        let urls = Set(metadataItems.compactMap(\.fileURL).filter { !$0.normalizedPath.hasPrefix(library + "/") })
        let isNew = !urls.subtracting(knownURLs).isEmpty
        knownURLs = urls
        if isNew { onNewCapture?() }
    }
}
