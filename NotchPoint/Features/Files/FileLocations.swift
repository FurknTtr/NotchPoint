//
//  FileLocations.swift
//  NotchPoint
//

import AppKit

/// Konum menüsünün önbelleği. Başlık her çizildiğinde diskleri sistemden okumak ve her
/// favorinin var olup olmadığını diske sormak yerine sonuçlar burada tutulur.
/// Disk takılıp çıkarılınca ve panel açıldığında (`refresh`) yenilenir.
@Observable
final class LocationsCache {
    private(set) var volumes: [FileLocation] = []

    @ObservationIgnored private var favoritesMemo: (paths: [String], locations: [FileLocation])?
    @ObservationIgnored private var mountTasks: [Task<Void, Never>] = []

    init() {
        volumes = FileLocations.volumes

        let center = NSWorkspace.shared.notificationCenter
        mountTasks = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification].map { name in
            Task { [weak self] in
                for await _ in center.notifications(named: name) {
                    self?.volumes = FileLocations.volumes
                }
            }
        }
    }

    /// Ayarlar'daki favori yolları değişmedikçe önceki sonucu döner (diske gitmez).
    func favorites(from paths: [String]) -> [FileLocation] {
        if let memo = favoritesMemo, memo.paths == paths { return memo.locations }
        let urls = paths.map { URL(filePath: $0, directoryHint: .isDirectory) }
        let locations = FileLocations.favorites(from: urls)
        favoritesMemo = (paths, locations)
        return locations
    }

    /// Panel açılınca: silinmiş favoriler ve diskler güncellensin.
    /// Diskler arka planda okunur (sekme geçiş animasyonunu takıltmasın).
    func refresh() {
        favoritesMemo = nil
        Task {
            volumes = await Self.loadVolumes()
        }
    }

    @concurrent
    nonisolated private static func loadVolumes() async -> [FileLocation] {
        FileLocations.volumes
    }
}

/// Konum menüsündeki hızlı erişim yeri (Finder kenar çubuğu gibi).
nonisolated struct FileLocation: Identifiable, Sendable {
    let name: String
    let symbol: String
    let url: URL

    var id: String { url.normalizedPath }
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

    /// Kullanıcının Ayarlar'da seçtiği favoriler, verilen sırayla. Silinmiş klasörler atlanır.
    static func favorites(from urls: [URL]) -> [FileLocation] {
        urls
            .filter { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
            .map(location(for:))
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
        return FileLocation(name: name, symbol: symbol, url: url)
    }

    /// Takılı diskler. Dahili disk (Macintosh HD) her zaman ilk sırada ve her zaman listede.
    static var volumes: [FileLocation] {
        let root = URL(filePath: "/", directoryHint: .isDirectory)
        let mounted = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeLocalizedNameKey],
            options: [.skipHiddenVolumes]
        ) ?? []
        let external = mounted.filter { $0.normalizedPath != "/" }

        return ([root] + external).map { url in
            let name = (try? url.resourceValues(forKeys: [.volumeLocalizedNameKey]))?.volumeLocalizedName
            let isRoot = url.normalizedPath == "/"
            return FileLocation(
                name: name ?? (isRoot ? "Macintosh HD" : url.lastPathComponent),
                symbol: isRoot ? "internaldrive" : "externaldrive",
                url: url
            )
        }
    }

    private static func userDirectory(_ directory: FileManager.SearchPathDirectory) -> URL {
        FileManager.default.urls(for: directory, in: .userDomainMask).first ?? home
    }
}
