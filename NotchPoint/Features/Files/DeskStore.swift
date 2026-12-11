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
}

nonisolated struct DeskEntry: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    /// Boş olabilir: yeni eklenen öğenin bookmark'ı arka planda oluşturulurken.
    var bookmark: Data
    /// Dosya bulunamazsa adını gösterebilmek için son bilinen yol.
    var lastKnownPath: String
}

/// Desk'teki bir kısayolun çözülmüş hâli. `file == nil` ise asıl dosya silinmiş.
struct DeskItem: Identifiable {
    let entryID: UUID
    let name: String
    let file: FileItem?

    var id: UUID { entryID }
}

enum DeskLayout: String, Codable {
    /// Panelde sadece desk; arama her yerde arar ve sonuçlar desk'e eklenebilir.
    case deskOnly
    /// Solda klasör, sağda desk; klasörden desk'e sürükleyerek eklenir.
    case sideBySide
    /// İki desk yan yana; aralarında sürükleyerek taşınır. Sadece 2 desk varken.
    case twoDesks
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
    static let maxDesks = 2

    private(set) var desks: [Desk] = []
    /// Açık olan desk; `nil` ise normal klasör görünümü.
    var activeDeskID: UUID? {
        didSet {
            if let activeDeskID { lastActiveDeskID = activeDeskID }
        }
    }

    /// Klasör görünümündeyken mod seçiciye basılırsa açılacak desk.
    @ObservationIgnored private var lastActiveDeskID: UUID?
    var layout: DeskLayout = .deskOnly {
        didSet { scheduleSave() }
    }

    private(set) var resolvedItems: [UUID: [DeskItem]] = [:]

    @ObservationIgnored private let fileURL = AppSupport.directory.appending(path: "desks.json")
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTasks: [UUID: Task<Void, Never>] = [:]

    init() {
        load()
        refresh()
    }

    var canCreateDesk: Bool { desks.count < Self.maxDesks }

    /// İki desk modu seçili ama tek desk kaldıysa "sadece desk" gibi davranılır.
    var effectiveLayout: DeskLayout {
        layout == .twoDesks && desks.count < 2 ? .deskOnly : layout
    }

    /// Klasör gizli mi? (Sadece desk veya iki desk modu.) Bu modlarda arama her yerde arar.
    var hidesFolder: Bool {
        activeDeskID != nil && effectiveLayout != .sideBySide
    }

    /// Şu an ekranda görünen desk'ler.
    var visibleDesks: [Desk] {
        guard let activeDeskID else { return [] }
        if effectiveLayout == .twoDesks { return desks }
        return desks.filter { $0.id == activeDeskID }
    }

    /// Mod seçiciden: verilen modu seçer, desk kapalıysa en son açılan desk'i (yoksa ilkini) açar.
    func open(in layout: DeskLayout) {
        self.layout = layout
        guard activeDeskID == nil else { return }
        let last = desks.first { $0.id == lastActiveDeskID }
        activeDeskID = (last ?? desks.first)?.id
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

    // MARK: - Desk yönetimi

    /// Yeni desk oluşturur ve açar. İsim verilmezse "Desk 1", "Desk 2"…
    @discardableResult
    func createDesk() -> UUID? {
        guard canCreateDesk else { return nil }
        let desk = Desk(id: UUID(), name: nextDefaultName, entries: [])
        desks.append(desk)
        resolvedItems[desk.id] = []
        activeDeskID = desk.id
        scheduleSave()
        return desk.id
    }

    /// Kullanılmayan en küçük numara: Desk 1 silinip Desk 2 kaldıysa yeni desk "Desk 1" olur.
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
        if activeDeskID == deskID { activeDeskID = nil }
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
        var layout: DeskLayout
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let stored = try? JSONDecoder().decode(Stored.self, from: data)
        else { return }
        desks = Array(stored.desks.prefix(Self.maxDesks))
        layout = stored.layout
    }

    /// Arka arkaya gelen değişiklikleri birleştirip tek seferde, ana iş parçacığı dışında yazar.
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            guard let data = try? encoder.encode(Stored(desks: desks, layout: layout)) else { return }
            await Self.write(data, to: fileURL)
        }
    }

    @concurrent
    nonisolated private static func write(_ data: Data, to url: URL) async {
        try? data.write(to: url, options: .atomic)
    }
}
