//
//  FileSearch.swift
//  NotchPoint
//

import Foundation

/// Arama kapsamı: içinde bulunulan klasör (ve alt klasörleri) ya da her yer.
enum FileSearchScope: Hashable {
    case currentFolder, everywhere
}

/// Dosya adına göre Spotlight araması.
@Observable
final class FileSearch {
    private(set) var results: [FileItem] = []
    private(set) var isSearching = false

    @ObservationIgnored private let query = SpotlightQuery()
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    /// Her yeni aramada artar; eski aramanın geç gelen sonucu yenisinin üstüne yazılmasın.
    @ObservationIgnored private var generation = 0

    private let resultLimit = 80
    private let debounceDelay: Duration = .milliseconds(200)

    init() {
        query.onResults = { [weak self] metadataItems in
            self?.receive(metadataItems)
        }
    }

    /// Yollar ana iş parçacığında (ucuz) alınır; dosya bilgisi diskten arka planda okunur.
    private func receive(_ metadataItems: [NSMetadataItem]) {
        let urls = metadataItems.compactMap(\.fileURL)
        let current = generation

        Task {
            let items = await Self.makeItems(from: urls)
            guard current == generation else { return }
            results = items
            isSearching = false
        }
    }

    @concurrent
    nonisolated private static func makeItems(from urls: [URL]) async -> [FileItem] {
        urls.filter(isVisible).compactMap(FileItem.init(url:))
    }

    /// - Parameter folder: Bu klasör ve alt klasörlerinde ara; `nil` ise her yerde
    ///   (ev klasörü + Uygulamalar).
    func search(_ text: String, in folder: URL?) {
        debounceTask?.cancel()
        generation += 1

        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            cancel()
            return
        }

        isSearching = true
        debounceTask = Task { [weak self, debounceDelay, resultLimit] in
            try? await Task.sleep(for: debounceDelay)
            guard let self, !Task.isCancelled else { return }

            // Spotlight joker karakterleri; kullanıcı metnindeki * ve ? kaçırılır.
            let escaped = trimmed
                .replacingOccurrences(of: "*", with: "\\*")
                .replacingOccurrences(of: "?", with: "\\?")
            let predicate = NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemFSNameKey, "*\(escaped)*")

            let scopes: [Any] = folder.map { [$0] } ?? [NSMetadataQueryUserHomeScope, FileLocations.applications]

            self.query.start(
                predicate: predicate,
                scopes: scopes,
                sortedBy: "kMDItemDateAdded",
                limit: resultLimit,
                live: false
            )
        }
    }

    func cancel() {
        debounceTask?.cancel()
        query.stop()
        results = []
        isSearching = false
    }

    nonisolated private static let homeLibraryPath = FileLocations.home.normalizedPath + "/Library/"
    nonisolated private static let iCloudDrivePath = homeLibraryPath + "Mobile Documents/"

    /// Gizli klasörlerin (.git vb.) ve ~/Library'deki uygulama verilerinin içindekileri gösterme.
    /// iCloud Drive ~/Library altında olduğu için istisna.
    nonisolated private static func isVisible(_ url: URL) -> Bool {
        let path = url.normalizedPath
        if path.hasPrefix(homeLibraryPath), !path.hasPrefix(iCloudDrivePath) { return false }
        return !url.pathComponents.contains { $0.hasPrefix(".") }
    }
}
