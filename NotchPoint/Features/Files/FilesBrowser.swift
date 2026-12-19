//
//  FilesBrowser.swift
//  NotchPoint
//

import Foundation

/// Dosyalar sekmesinin durumu: açık sayfalar ve her birinin içeriği.
/// Panel kapanıp açılınca kaybolmasın diye görünümün dışında yaşar.
@Observable
final class FilesBrowser {
    private(set) var rootURL: URL?
    private(set) var panes = FilesPanes()
    /// En son tıklanan sayfa: klavye, yol çubuğu ve "Bu klasör" araması buna bakar.
    private var lastActive: FilesSource?

    let folder = FolderModel()
    let downloads = FolderModel()
    let opened = RecentlyOpened()

    let search = FileSearch()
    let recents = RecentDownloads()
    let desks = DeskStore()
    let locations = LocationsCache()

    init() {
        recents.start()
    }

    /// Ayarlar'daki başlangıç klasörü. İndirilenler'in kendi sayfası olduğu için o seçiliyken sekme
    /// İndirilenler ile, Klasörler sayfası da ev klasöründen başlar (ikisi aynı yeri göstermesin).
    func setRoot(_ url: URL) {
        guard url.normalizedPath != rootURL?.normalizedPath else { return }
        rootURL = url
        downloads.go(to: FileLocations.downloads)
        folder.go(to: startsInDownloads ? FileLocations.home : url)
        panes.open(startsInDownloads ? .downloads : .folder)
    }

    var startsInDownloads: Bool {
        rootURL?.normalizedPath == FileLocations.downloads.normalizedPath
    }

    // MARK: - Sayfalar

    var activeSource: FilesSource {
        if let lastActive, panes.sources.contains(lastActive) { return lastActive }
        return panes.sources[0]
    }

    func activate(_ source: FilesSource) {
        if lastActive != source { lastActive = source }
    }

    /// Baloncuğa tıklama. İndirilenler'in içinde gezilmişse baştan açılır.
    func open(_ source: FilesSource) {
        if source == .downloads { downloads.go(to: FileLocations.downloads) }
        panes.open(source)
        activate(source)
    }

    /// Baloncuğu yarıya bırakma (veya sağ tık › Sola / Sağa Aç).
    func open(_ source: FilesSource, on side: PaneSide) {
        panes.open(source, on: side)
        activate(source)
    }

    func close(_ source: FilesSource) {
        panes.close(source)
    }

    func items(in source: FilesSource) -> [FileItem] {
        switch source {
        case .folder: folder.items
        case .recent: opened.items
        case .downloads: downloads.items
        case .desk(let id): desks.files(in: id)
        }
    }

    // MARK: - Klasörler

    func folder(for source: FilesSource) -> FolderModel? {
        switch source {
        case .folder: folder
        case .downloads: downloads
        case .recent, .desk: nil
        }
    }

    /// Yol çubuğunun gösterdiği klasör: etkin sayfa klasörse o, değilse yanındaki. Hiç klasör açık değilse `nil`.
    var shownFolder: FolderModel? {
        folder(for: activeSource) ?? panes.sources.lazy.compactMap(folder(for:)).first
    }

    /// Bir klasörün içine gir. Klasör sayfasındaysak aynı yerde açılır; desk'teysek yandaki klasör
    /// sayfasında, o da yoksa desk'in yerine açılan klasör sayfasında.
    func enter(_ url: URL, from source: FilesSource?) {
        if let source, let model = folder(for: source) {
            model.go(to: url)
        } else if let shownFolder {
            shownFolder.go(to: url)
        } else {
            folder.go(to: url)
            if let source, panes.sources.contains(source) {
                panes.replace(source, with: .folder)
            } else {
                panes.open(.folder)
            }
            activate(.folder)
        }
    }

    /// Üç nokta menüsünden bir yer seçildi: Klasörler sayfası açıksa orada, değilse bütün sayfa.
    func openLocation(_ url: URL) {
        folder.go(to: url)
        if !panes.sources.contains(.folder) { panes.open(.folder) }
        activate(.folder)
    }

    // MARK: - Desk'ler

    /// Yeni desk oluşturup açar.
    func createDesk() -> Desk? {
        guard let id = desks.createDesk() else { return nil }
        open(.desk(id))
        return desks.desks.first { $0.id == id }
    }

    func deleteDesk(_ id: UUID) {
        panes.remove(.desk(id))
        desks.deleteDesk(id)
    }
}
