//
//  FolderModel.swift
//  NotchPoint
//

import Foundation

/// İçinde gezilen klasör ve öğeleri. Klasör değişince kendiliğinden yenilenir.
@Observable
final class FolderModel {
    /// `nil` ise klasörde değiliz, yerler listesi görünür.
    private(set) var currentURL: URL?
    private(set) var items: [FileItem] = []
    private(set) var errorMessage: String?

    @ObservationIgnored private let watcher = FolderWatcher()
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init() {
        watcher.onChange = { [weak self] in self?.reload() }
    }

    // MARK: - Gezinme

    func go(to url: URL) {
        guard url.normalizedPath != currentURL?.normalizedPath else { return }
        currentURL = url
        items = []
        errorMessage = nil
        watcher.watch(url)
        reload()
    }

    /// Klasörden çık: yerler listesine dönülür.
    func close() {
        currentURL = nil
        items = []
        errorMessage = nil
        loadTask?.cancel()
        watcher.stop()
    }

    // MARK: - Yükleme

    func reload() {
        guard let url = currentURL else { return }
        loadTask?.cancel()
        loadTask = Task {
            let result = await Self.scan(url)
            guard !Task.isCancelled, url.normalizedPath == currentURL?.normalizedPath else { return }

            switch result {
            case .success(let items):
                self.items = items
                errorMessage = nil
            case .failure:
                items = []
                errorMessage = loc("Klasör okunamadı")
            }
        }
    }

    /// Klasörü ana thread dışında tarar; gizli ve yarım inen dosyaları ayıklar, en yeniyi başa koyar.
    @concurrent
    nonisolated private static func scan(_ url: URL) async -> Result<[FileItem], Error> {
        do {
            let urls = try FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: FileItem.resourceKeys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            )
            let items = urls
                .compactMap(FileItem.init(url:))
                .sorted { $0.date > $1.date }
            return .success(items)
        } catch {
            return .failure(error)
        }
    }
}
