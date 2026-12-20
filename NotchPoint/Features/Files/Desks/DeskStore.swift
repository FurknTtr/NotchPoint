//
//  DeskStore.swift
//  NotchPoint
//

import Foundation

/// Sanal klasör ("çalışma masası"). Dosyaların kendisini değil, onlara giden
/// bookmark'ları tutar: hiçbir şey kopyalanmaz veya taşınmaz. Bookmark sayesinde
/// dosya başka klasöre taşınsa ya da adı değişse bile kısayol onu bulmaya devam eder.
nonisolated struct Desk: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    var entries: [DeskEntry]
    /// `DeskTint` adı. Eski kayıtlarda yok, açılışta verilir.
    var colorName: String? = nil
}

nonisolated struct DeskEntry: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    /// Boş olabilir: yeni eklenen öğenin bookmark'ı arka planda oluşturulurken.
    var bookmark: Data
    /// Dosya bulunamazsa adını gösterebilmek için son bilinen yol.
    var lastKnownPath: String
    /// Bu desk'ten oluşturulan zip; yeniden zip'lerken içine konmaz.
    var isArchive: Bool? = nil
}

/// Desk'teki bir kısayolun çözülmüş hâli. `file == nil` ise asıl dosya silinmiş.
struct DeskItem: Identifiable {
    let entryID: UUID
    let name: String
    let file: FileItem?

    var id: UUID { entryID }
}

/// Bir kaydın arka planda çözülmüş sonucu.
nonisolated private struct ResolvedEntry: Sendable {
    let file: FileItem?
    /// Bookmark eskimişse veya hiç yoksa yeni oluşturulan.
    let freshBookmark: Data?
    let currentPath: String?
}

/// Performans notu: ekleme/silme/taşıma arayüzü anında günceller (iyimser güncelleme);
/// bookmark oluşturma, bookmark çözme ve diske yazma ana iş parçacığı dışında yapılır.
@Observable
final class DeskStore {
    static let maxDesks = 8

    private(set) var desks: [Desk] = []
    /// Ekranda duran desk'ler; uygulama kapansa da hatırlanır.
    private(set) var panes = DeskPanes()
    private(set) var resolvedItems: [UUID: [DeskItem]] = [:]

    @ObservationIgnored private let fileURL = AppSupport.directory.appending(path: "desks.json")
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTasks: [UUID: Task<Void, Never>] = [:]

    init() {
        load()
        refresh()
    }

    var canCreateDesk: Bool { desks.count < Self.maxDesks }

    func desk(_ id: UUID) -> Desk? {
        desks.first { $0.id == id }
    }

    func items(in deskID: UUID) -> [DeskItem] {
        resolvedItems[deskID] ?? []
    }

    func files(in deskID: UUID) -> [FileItem] {
        items(in: deskID).compactMap(\.file)
    }

    func contains(_ url: URL, in deskID: UUID) -> Bool {
        let path = url.normalizedPath
        return desks.first { $0.id == deskID }?.entries.contains { $0.lastKnownPath == path } ?? false
    }

    // MARK: - Ekrandaki desk'ler

    func arrange(_ change: (inout DeskPanes) -> Void) {
        let old = panes
        change(&panes)
        if panes != old { scheduleSave() }
    }

    // MARK: - Desk yönetimi

    /// Yeni desk oluşturup en sağda açar (yer yoksa sağdakinin yerine). Adı "Desk 1", "Desk 2"…
    func createDesk() -> Desk? {
        guard canCreateDesk else { return nil }
        let desk = Desk(id: UUID(), name: nextDefaultName, entries: [], colorName: DeskTint.unused(by: desks).rawValue)
        desks.append(desk)
        resolvedItems[desk.id] = []
        panes.open(desk.id, at: .right)
        scheduleSave()
        return desk
    }

    /// Kullanılmayan en küçük numara: Desk 1 silinip Desk 2 kaldıysa yenisi "Desk 1" olur.
    var nextDefaultName: String {
        let names = Set(desks.map(\.name))
        let number = (1...Self.maxDesks + 1).first { !names.contains("Desk \($0)") } ?? desks.count + 1
        return "Desk \(number)"
    }

    func rename(_ deskID: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = desks.firstIndex(where: { $0.id == deskID }) else { return }
        desks[index].name = trimmed
        scheduleSave()
    }

    func deleteDesk(_ deskID: UUID) {
        desks.removeAll { $0.id == deskID }
        resolvedItems[deskID] = nil
        refreshTasks[deskID]?.cancel()
        panes.reconcile(with: desks.map(\.id))
        scheduleSave()
    }

    // MARK: - Kısayollar

    /// Dışarıdan gelen URL'ler için (dosya bilgisi diskten okunur). Eklenen kayıtları döner.
    @discardableResult
    func add(_ urls: [URL], to deskID: UUID) -> [UUID] {
        let files = urls
            .filter { $0.isFileURL && !contains($0, in: deskID) }
            .compactMap(FileItem.init(url:))
        return add(files, to: deskID)
    }

    /// Öğe arayüzde hemen görünür; bookmark arka planda oluşturulur.
    /// Panel içinden gelen öğelerin bilgisi zaten hazır olduğu için diske hiç gidilmez.
    /// Eklenen kayıtları döner (zaten desk'te olanlar eklenmez).
    @discardableResult
    func add(_ files: [FileItem], to deskID: UUID) -> [UUID] {
        guard let index = desks.firstIndex(where: { $0.id == deskID }) else { return [] }

        var newItems: [DeskItem] = []
        for file in files where !contains(file.url, in: deskID) {
            let entry = DeskEntry(id: UUID(), bookmark: Data(), lastKnownPath: file.url.normalizedPath)
            desks[index].entries.append(entry)
            newItems.append(DeskItem(entryID: entry.id, name: file.name, file: file))
        }
        guard !newItems.isEmpty else { return [] }

        resolvedItems[deskID, default: []].append(contentsOf: newItems)
        createBookmarks(for: newItems, in: deskID)
        return newItems.map(\.entryID)
    }

    /// Sadece kısayolu kaldırır; asıl dosyaya dokunulmaz.
    func remove(entryID: UUID, from deskID: UUID) {
        guard let index = desks.firstIndex(where: { $0.id == deskID }) else { return }
        desks[index].entries.removeAll { $0.id == entryID }
        resolvedItems[deskID]?.removeAll { $0.entryID == entryID }
        scheduleSave()
    }

    func remove(_ url: URL, from deskID: UUID) {
        let path = url.normalizedPath
        guard let entry = desks.first(where: { $0.id == deskID })?.entries.first(where: { $0.lastKnownPath == path })
        else { return }
        remove(entryID: entry.id, from: deskID)
    }

    /// Kısayolu bir desk'ten diğerine taşır (kopyalamaz). Hedefte zaten varsa sadece kaynaktan çıkar.
    /// Kayıt hedefe eklendiyse `true` döner.
    @discardableResult
    func move(entryID: UUID, from sourceID: UUID, to targetID: UUID) -> Bool {
        guard sourceID != targetID,
              let source = desks.firstIndex(where: { $0.id == sourceID }),
              let target = desks.firstIndex(where: { $0.id == targetID }),
              let entry = desks[source].entries.first(where: { $0.id == entryID })
        else { return false }

        let alreadyInTarget = desks[target].entries.contains { $0.lastKnownPath == entry.lastKnownPath }
        if !alreadyInTarget {
            desks[target].entries.append(entry)
            if let item = resolvedItems[sourceID]?.first(where: { $0.entryID == entryID }) {
                resolvedItems[targetID, default: []].append(item)
            }
        }
        desks[source].entries.removeAll { $0.id == entryID }
        resolvedItems[sourceID]?.removeAll { $0.entryID == entryID }

        scheduleSave()
        return !alreadyInTarget
    }

    // MARK: - Zip

    /// Şu an zip'lenen desk'ler.
    private(set) var archiving: Set<UUID> = []
    /// Zip'i az önce başarısız olan desk'ler; başlıklarında kısa süre ünlem durur.
    private(set) var archiveFailures: Set<UUID> = []

    func canArchive(_ deskID: UUID) -> Bool {
        !archiving.contains(deskID) && !archivableURLs(in: deskID).isEmpty
    }

    private func archivableURLs(in deskID: UUID) -> [URL] {
        let archives = Set(desk(deskID)?.entries.filter { $0.isArchive == true }.map(\.id) ?? [])
        return items(in: deskID).filter { !archives.contains($0.entryID) }.compactMap { $0.file?.url }
    }

    /// Desk'teki her şeyi İndirilenler'de tek zip yapar, zip'i desk'e de ekler.
    func archive(_ deskID: UUID) async {
        guard canArchive(deskID), let name = desk(deskID)?.name else { return }
        archiving.insert(deskID)
        archiveFailures.remove(deskID)
        let url = try? await DeskArchive.make(named: name, from: archivableURLs(in: deskID), in: FileLocations.downloads)
        archiving.remove(deskID)

        guard let url else {
            archiveFailures.insert(deskID)
            try? await Task.sleep(for: .seconds(3))
            archiveFailures.remove(deskID)
            return
        }
        let added = add([url], to: deskID)
        if let index = desks.firstIndex(where: { $0.id == deskID }) {
            for entry in desks[index].entries.indices where added.contains(desks[index].entries[entry].id) {
                desks[index].entries[entry].isArchive = true
            }
            scheduleSave()
        }
    }

    // MARK: - Bookmark'lar (arka plan)

    private func createBookmarks(for items: [DeskItem], in deskID: UUID) {
        let pairs = items.compactMap { item in item.file.map { (item.entryID, $0.url) } }

        Task {
            let bookmarks = await Self.makeBookmarks(pairs)
            guard let index = desks.firstIndex(where: { $0.id == deskID }) else { return }
            for (entryID, data) in bookmarks {
                if let entryIndex = desks[index].entries.firstIndex(where: { $0.id == entryID }) {
                    desks[index].entries[entryIndex].bookmark = data
                }
            }
            scheduleSave()
        }
    }

    @concurrent
    nonisolated private static func makeBookmarks(_ pairs: [(UUID, URL)]) async -> [(UUID, Data)] {
        pairs.compactMap { id, url in
            (try? url.bookmarkData()).map { (id, $0) }
        }
    }

    // MARK: - Çözümleme (arka plan)

    func refresh() {
        desks.forEach { refresh($0.id) }
    }

    /// Bookmark'ları güncel konumlarına arka planda çözer; dosya taşındıysa kayıt da güncellenir.
    func refresh(_ deskID: UUID) {
        guard let desk = desks.first(where: { $0.id == deskID }) else { return }
        let entries = desk.entries

        refreshTasks[deskID]?.cancel()
        refreshTasks[deskID] = Task {
            let results = await Self.resolve(entries)
            guard !Task.isCancelled else { return }
            apply(results, to: deskID)
        }
    }

    private func apply(_ results: [UUID: ResolvedEntry], to deskID: UUID) {
        guard let index = desks.firstIndex(where: { $0.id == deskID }) else { return }

        let previous = Dictionary(uniqueKeysWithValues: items(in: deskID).map { ($0.entryID, $0) })
        var didChange = false
        var items: [DeskItem] = []

        // Çözüm sürerken eklenen/silinen kayıtlar da doğru kalsın diye güncel listeden gidilir.
        for entryIndex in desks[index].entries.indices {
            let entry = desks[index].entries[entryIndex]
            guard let result = results[entry.id] else {
                if let item = previous[entry.id] { items.append(item) }
                continue
            }

            if let fresh = result.freshBookmark {
                desks[index].entries[entryIndex].bookmark = fresh
                didChange = true
            }
            if let path = result.currentPath, path != entry.lastKnownPath {
                desks[index].entries[entryIndex].lastKnownPath = path
                didChange = true
            }

            let name = result.file?.name ?? URL(filePath: entry.lastKnownPath).lastPathComponent
            items.append(DeskItem(entryID: entry.id, name: name, file: result.file))
        }

        resolvedItems[deskID] = items
        if didChange { scheduleSave() }
    }

    @concurrent
    nonisolated private static func resolve(_ entries: [DeskEntry]) async -> [UUID: ResolvedEntry] {
        var results: [UUID: ResolvedEntry] = [:]

        for entry in entries {
            var isStale = false
            let resolved = entry.bookmark.isEmpty ? nil : try? URL(
                resolvingBookmarkData: entry.bookmark,
                options: [.withoutUI, .withoutMounting],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            // Bookmark henüz yoksa veya çözülemiyorsa son bilinen yola bak.
            let url = resolved ?? URL(filePath: entry.lastKnownPath)

            guard isAvailable(url), let file = FileItem(url: url) else {
                results[entry.id] = ResolvedEntry(file: nil, freshBookmark: nil, currentPath: nil)
                continue
            }

            let needsBookmark = isStale || resolved == nil
            results[entry.id] = ResolvedEntry(
                file: file,
                freshBookmark: needsBookmark ? try? url.bookmarkData() : nil,
                currentPath: url.normalizedPath
            )
        }
        return results
    }

    /// Çöp Kutusu'na atılmış dosyalar da "bulunamadı" sayılır.
    nonisolated private static func isAvailable(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
            && !url.pathComponents.contains(".Trash")
    }

    // MARK: - Kalıcılık (arka plan)

    private struct Stored: Codable {
        var desks: [Desk]
        /// Artık kullanılmıyor. Uygulamanın eski sürümü bu alanı bulamazsa dosyayı okuyamaz ve desk'leri
        /// boş sanıp üzerine yazardı; o yüzden yazılmaya devam ediyor.
        var layout: String? = "deskOnly"
        var shown: [UUID]?
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let stored = try? JSONDecoder().decode(Stored.self, from: data)
        else { return }
        desks = stored.desks
        for index in desks.indices {
            if desks[index].colorName.flatMap(DeskTint.init) == nil {
                desks[index].colorName = DeskTint.unused(by: desks).rawValue
            }
            // Kısa bir süre adları "Point 1", "Point 2"ydi. Kullanıcının kendi verdiği adlara dokunulmaz.
            let name = desks[index].name
            if name.hasPrefix("Point "), Int(name.dropFirst(6)) != nil {
                let new = "Desk " + name.dropFirst(6)
                if !desks.contains(where: { $0.name == new }) { desks[index].name = new }
            }
        }
        panes = DeskPanes(shown: stored.shown ?? [])
        panes.reconcile(with: desks.map(\.id))
    }

    /// Arka arkaya gelen değişiklikleri birleştirip tek seferde, ana iş parçacığı dışında yazar.
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            guard let data = try? encoder.encode(Stored(desks: desks, shown: panes.shown)) else { return }
            await Self.write(data, to: fileURL)
        }
    }

    @concurrent
    nonisolated private static func write(_ data: Data, to url: URL) async {
        try? data.write(to: url, options: .atomic)
    }
}
