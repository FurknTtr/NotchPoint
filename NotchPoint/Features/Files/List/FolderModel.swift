//
//  FolderModel.swift
//  NotchPoint
//

import AppKit

/// İçinde gezilen klasör ve öğeleri. Klasör değişince kendiliğinden yenilenir.
@Observable
final class FolderModel {
    /// `nil` ise klasörde değiliz, yerler listesi görünür.
    private(set) var currentURL: URL?
    private(set) var items: [FileItem] = []
    private(set) var errorMessage: String?
    /// Okunamamasının sebebi macOS izni (kullanıcı "İzin Verme" demiş): Sistem Ayarları'na yönlendirilir.
    private(set) var isAccessDenied = false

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
                isAccessDenied = false
            case .failure(let error):
                items = []
                isAccessDenied = Self.isPermissionError(error)
                errorMessage = isAccessDenied ? loc("Bu klasöre erişim izni verilmedi.") : loc("Klasör okunamadı")
            }
        }
    }

    /// macOS izni yüzünden okunamadı mı (Cocoa "izin yok" ya da alttaki EPERM / EACCES).
    nonisolated private static func isPermissionError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain, nsError.code == NSFileReadNoPermissionError { return true }
        let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
        return underlying?.domain == NSPOSIXErrorDomain && [Int(EPERM), Int(EACCES)].contains(underlying?.code ?? 0)
    }

    /// Reddedilen izin sadece Sistem Ayarları › Gizlilik ve Güvenlik › Dosyalar ve Klasörler'den açılır (macOS bir daha sormaz).
    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
            NSWorkspace.shared.open(url)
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
