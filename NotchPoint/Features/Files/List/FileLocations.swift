//
//  FileLocations.swift
//  NotchPoint
//

import AppKit

/// Klasörler listesinin girişi: Ayarlar'daki favoriler, altında diskler. Diskten arka planda okunur; panel
/// açılınca, favoriler değişince ve disk takılıp çıkarılınca yenilenir.
@Observable
final class Places {
    private(set) var items: [FileItem] = []

    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var mountTasks: [Task<Void, Never>] = []

    init() {
        refresh()

        let center = NSWorkspace.shared.notificationCenter
        mountTasks = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification].map { name in
            Task { [weak self] in
                for await _ in center.notifications(named: name) { self?.refresh() }
            }
        }
    }

    func refresh() {
        let favorites = AppSettings.shared.favoriteFolderURLs
        refreshTask?.cancel()
        refreshTask = Task {
            let loaded = await Self.load(favorites)
            if !Task.isCancelled { items = loaded }
        }
    }

    func contains(_ url: URL) -> Bool {
        items.contains { $0.url.normalizedPath == url.normalizedPath }
    }

    /// Silinmiş favoriler atlanır (`FileItem` okunamayan adreste `nil`).
    @concurrent
    nonisolated private static func load(_ favorites: [URL]) async -> [FileItem] {
        var seen: Set<String> = []
        return (favorites + FileLocations.volumes)
            .filter { seen.insert($0.normalizedPath).inserted }
            .compactMap(FileItem.init(url:))
    }
}

/// Ayarlar'daki favori satırının adı ve simgesi.
nonisolated struct FileLocation: Sendable {
    let name: String
    let symbol: String
}

nonisolated enum FileLocations {
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    static var desktop: URL { userDirectory(.desktopDirectory) }
    static var documents: URL { userDirectory(.documentDirectory) }
    static var downloads: URL { userDirectory(.downloadsDirectory) }
    static let applications = URL(filePath: "/Applications", directoryHint: .isDirectory)

    static var iCloudDrive: URL? {
        let url = home.appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil
    }

    /// Bilinen klasörlere özel ikon, diğerlerine klasör ikonu.
    static func location(for url: URL) -> FileLocation {
        let path = url.normalizedPath
        let name = FileManager.default.displayName(atPath: url.path(percentEncoded: false))
        let symbol = switch path {
        case home.normalizedPath: "house"
        case desktop.normalizedPath: "menubar.dock.rectangle"
        case documents.normalizedPath: "doc"
        case downloads.normalizedPath: "arrow.down.circle"
        case applications.normalizedPath: "square.grid.2x2"
        case iCloudDrive?.normalizedPath: "icloud"
        default: "folder"
        }
        return FileLocation(name: name, symbol: symbol)
    }

    /// Takılı diskler. Dahili disk (Macintosh HD) her zaman ilk sırada ve her zaman listede.
    static var volumes: [URL] {
        let mounted = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [],
            options: [.skipHiddenVolumes]
        ) ?? []
        return [URL(filePath: "/", directoryHint: .isDirectory)] + mounted.filter { $0.normalizedPath != "/" }
    }

    private static func userDirectory(_ directory: FileManager.SearchPathDirectory) -> URL {
        FileManager.default.urls(for: directory, in: .userDomainMask).first ?? home
    }
}
