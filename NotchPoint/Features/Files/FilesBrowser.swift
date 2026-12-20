//
//  FilesBrowser.swift
//  NotchPoint
//

import Foundation

/// Dosyalar sekmesinin durumu: soldaki liste ve sağdaki desk'ler.
/// Panel kapanıp açılınca kaybolmasın diye görünümün dışında yaşar.
@Observable
final class FilesBrowser {
    /// Soldaki liste; `nil` ise kapalı, sekmenin tamamı desk'lerin.
    private(set) var source: ListSource? = .downloads
    /// Arama kapanınca dönülecek liste.
    private var sourceBeforeSearch: ListSource?

    let recents = RecentDownloads()
    let opened = RecentlyOpened()
    let places = Places()
    let folder = FolderModel()
    let search = FileSearch()
    let desks = DeskStore()

    init() {
        recents.start()
    }

    /// Baloncuğa basma: listeyi açar, zaten açıksa kapatır.
    func toggle(_ newSource: ListSource) {
        source = source == newSource ? nil : newSource
        forgetFolder()
    }

    /// Klasörler hep baştan (yerler listesinden) açılır, en son nerede kalındığı hatırlanmaz.
    func forgetFolder() {
        folder.close()
    }

    func openSearch() {
        guard source != .search else { return }
        sourceBeforeSearch = source
        source = .search
    }

    func closeSearch() {
        if source == .search { source = sourceBeforeSearch }
    }

    /// Arama bir klasörün içindeyken açıldıysa önce o klasörde arar.
    var canSearchFolder: Bool {
        source == .search && sourceBeforeSearch == .folder && folder.currentURL != nil
    }

    // MARK: - Klasörler

    var showsPlaces: Bool { source == .folder && folder.currentURL == nil }

    /// Bir klasörün içine gir (liste, arama sonucu veya desk'ten): soldaki listede açılır.
    func enter(_ url: URL) {
        folder.go(to: url)
        source = .folder
    }

    /// Bir üst klasöre; listedeki yerlerden birine (veya diskin köküne) gelindiyse yerler listesine.
    func goBack() {
        guard source == .folder, let url = folder.currentURL else { return }
        if places.contains(url) || url.normalizedPath == "/" {
            folder.close()
        } else {
            folder.go(to: url.deletingLastPathComponent())
        }
    }

    var listItems: [FileItem] {
        switch source {
        case .downloads: recents.items
        case .recent: opened.items
        case .folder: showsPlaces ? places.items : folder.items
        case .search: search.results
        case nil: []
        }
    }
}
