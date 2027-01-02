//
//  FilesBrowser.swift
//  NotchPoint
//

import Foundation

/// Dosyalar sekmesinin durumu: soldaki liste ve sağdaki desk'ler.
/// Panel kapanıp açılınca kaybolmasın diye görünümün dışında yaşar.
@Observable
final class FilesBrowser {
    /// Soldaki liste; `nil` ise kapalı, sekmenin tamamı desk'lerin. Uygulama açılınca Son kullanılanlar, sonra en son
    /// seçilen kalır (indirme olunca Son indirilenler'e geçilir, bkz. `LatestEvent`).
    private(set) var source: ListSource? = .recent {
        didSet { if source == .downloads { startDownloadsIfNeeded() } }
    }
    /// Arama kapanınca dönülecek liste.
    private var sourceBeforeSearch: ListSource?
    /// Listenin tür filtresi; başka listeye veya klasöre geçince kalkar.
    var kind: FileKind = .all

    let recents = RecentDownloads()
    let opened = RecentlyOpened()
    let places = Places()
    let folder = FolderModel()
    let search = FileSearch()
    let desks = DeskStore()
    let captures = ScreenCaptures()

    /// İndirilenler izni bir kez sorulduysa (cevabı ne olursa olsun) sorgu açılışta başlar, pencere bir daha çıkmaz.
    /// İlk kurulumda ise Son indirilenler ilk açılana kadar beklenir: izin, ne için istendiği belli olan anda sorulsun.
    /// O zamana kadar indirmeler izlenmez (yeşil nokta yok, indirme olunca Dosyalar açılmaz).
    private static let downloadsAskedKey = "downloadsAccessAsked"

    init() {
        if UserDefaults.standard.bool(forKey: Self.downloadsAskedKey) { recents.start() }
        captures.start()
        opened.desktop.onGranted = { [weak self] in
            self?.opened.restartIfRunning()
            self?.captures.start()
        }
    }

    /// Son indirilenler açılınca.
    private func startDownloadsIfNeeded() {
        guard !recents.isStarted else { return }
        UserDefaults.standard.set(true, forKey: Self.downloadsAskedKey)
        recents.start()
    }

    /// Baloncuğa basma: listeyi açar, zaten açıksa kapatır.
    func toggle(_ newSource: ListSource) {
        source = source == newSource ? nil : newSource
        kind = .all
        forgetFolder()
    }

    /// Dosya açıldı, sürüklendi, önizlendi veya desk'e eklendi: yeni indirme / yeni ekran görüntüsü işareti kalkar.
    func markSeen(_ url: URL) {
        recents.markSeen(url)
        captures.markSeen(url)
    }

    /// Listede yeşil nokta: Son indirilenler'de yeni inenler, Son kullanılanlar'da yeni ekran görüntüsü / kaydı.
    func isNew(_ item: FileItem) -> Bool {
        switch source {
        case .downloads: recents.isNew(item)
        case .recent: captures.isNew(item.url)
        default: false
        }
    }

    /// Yeni bir dosya inince çentik Dosyalar'dan açılır: Son indirilenler açık.
    func showDownloads() {
        show(.downloads)
    }

    /// Ekran görüntüsü / kaydı alınınca: Son kullanılanlar açık.
    func showRecent() {
        show(.recent)
    }

    /// Dışarıdan dosya sürüklenince: liste kapanır, ekranda sadece desk'ler.
    func showDesksOnly() {
        show(nil)
    }

    private func show(_ newSource: ListSource?) {
        guard source != newSource else { return }
        source = newSource
        sourceBeforeSearch = nil
        kind = .all
        forgetFolder()
    }

    /// Klasörler hep baştan (yerler listesinden) açılır, en son nerede kalındığı hatırlanmaz.
    func forgetFolder() {
        if source == .folder { kind = .all }
        folder.close()
    }

    /// Seçicide yanan liste: arama açıkken altındaki liste.
    var selectedList: ListSource? {
        source == .search ? sourceBeforeSearch : source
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
        kind = .all
    }

    /// Bir üst klasöre; listedeki yerlerden birine (veya diskin köküne) gelindiyse yerler listesine.
    func goBack() {
        guard source == .folder, let url = folder.currentURL else { return }
        kind = .all
        if places.contains(url) || url.normalizedPath == "/" {
            folder.close()
        } else {
            folder.go(to: url.deletingLastPathComponent())
        }
    }

    var listItems: [FileItem] {
        switch source {
        case .downloads: filtered(recents.items)
        case .recent: filtered(opened.items)
        case .folder: showsPlaces ? places.items : filtered(folder.items)
        case .search: search.results
        case nil: []
        }
    }

    private func filtered(_ items: [FileItem]) -> [FileItem] {
        kind == .all ? items : items.filter(kind.matches)
    }
}
