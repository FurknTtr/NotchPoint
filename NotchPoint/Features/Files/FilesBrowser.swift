//
//  FilesBrowser.swift
//  NotchPoint
//

import Foundation

/// Dosyalar sekmesinin durumu: kök klasör, içinde bulunulan klasör ve öğeler.
/// Panel kapanıp açılınca kaybolmasın diye görünümün dışında yaşar.
@Observable
final class FilesBrowser {
    private(set) var rootURL: URL?
    private(set) var currentURL: URL?
    private(set) var items: [FileItem] = []
    private(set) var errorMessage: String?

    let search = FileSearch()
    let recents = RecentDownloads()
    let desks = DeskStore()
    let locations = LocationsCache()

    @ObservationIgnored private let watcher = FolderWatcher()
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init() {
        watcher.onChange = { [weak self] in self?.reload() }
        recents.start()
    }

    /// Başlangıç klasöründe durulmaz; diskin köküne (/) kadar yukarı çıkılabilir.
    var canGoBack: Bool {
        guard let currentURL else { return false }
        return currentURL.normalizedPath != "/"
    }

    /// Yol çubuğu: ev klasörünün içindeysek ev klasöründen, değilsek diskin kökünden başlar.
    var breadcrumb: [URL] {
        guard var url = currentURL else { return [] }
        let home = FileLocations.home.normalizedPath
        var trail = [url]
        while url.normalizedPath != "/", url.normalizedPath != home {
            url = url.deletingLastPathComponent()
            trail.insert(url, at: 0)
        }
        return trail
    }

    // MARK: - Gezinme

    func setRoot(_ url: URL) {
        guard url.normalizedPath != rootURL?.normalizedPath else { return }
        rootURL = url
        navigate(to: url)
    }

    func enter(_ item: FileItem) {
        guard item.isDirectory else { return }
        navigate(to: item.url)
    }

    /// Yol çubuğundan veya arama sonucundan doğrudan bir klasöre git.
    func go(to url: URL) {
        guard url.normalizedPath != currentURL?.normalizedPath else { return }
        navigate(to: url)
    }

    func goBack() {
        guard canGoBack, let currentURL else { return }
        navigate(to: currentURL.deletingLastPathComponent())
    }

    private func navigate(to url: URL) {
        currentURL = url
        items = []
        errorMessage = nil
        watcher.watch(url)
        reload()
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
