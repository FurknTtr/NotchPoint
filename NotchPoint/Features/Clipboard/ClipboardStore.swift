//
//  ClipboardStore.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Pano geçmişi: en fazla 50 öğe (iğneliler hariç), uygulama kapanıp açılınca korunur.
///
/// Diskte: `Application Support/NotchPoint/Clipboard/`
/// - `history.json` — öğe listesi (önizleme + dosya adları)
/// - `<öğe-id>/` — öğenin pano biçimleri ve sürüklenebilir dosyası (txt/rtf/rtfd/png)
/// Öğe silinince veya 50 sınırı yüzünden düşünce klasörü de silinir.
@Observable
final class ClipboardStore {
    static let shared = ClipboardStore()
    nonisolated static let maxItems = 50
    /// Pano klasörünün toplam sınırı; aşılınca en eski öğeler silinir.
    nonisolated static let maxTotalBytes = 200 * 1024 * 1024
    static let maxPins = 20

    private(set) var items: [ClipboardItem] = []
    /// 50 sınırına sayılanlar.
    var unpinnedItems: [ClipboardItem] { items.filter { !$0.isPinned } }

    @ObservationIgnored let directory = AppSupport.directory.appending(path: "Clipboard", directoryHint: .isDirectory)
    @ObservationIgnored private var historyURL: URL { directory.appending(path: "history.json") }
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// Panodaki son "TIFF'i isteyince üret" sağlayıcısı; pano işini bitirene kadar yaşamalı.
    @ObservationIgnored private var tiffProvider: LazyTIFFProvider?

    private init() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        load()
        removeOrphanFolders()
    }

    func folder(for item: ClipboardItem) -> URL {
        directory.appending(path: item.id.uuidString, directoryHint: .isDirectory)
    }

    /// Sürüklenebilir dosyası varsa yolu (uzun metin veya görsel).
    func exportURL(for item: ClipboardItem) -> URL? {
        item.exportFileName.map { folder(for: item).appending(path: $0) }
    }

    /// Öğenin tam düz metni (önizleme 500 karakterle sınırlı; çeviri tamamını kullanır).
    func fullText(for item: ClipboardItem) -> String? {
        guard let fileName = item.representations[TypeID.string],
              let data = try? Data(contentsOf: folder(for: item).appending(path: fileName)),
              let text = String(data: data, encoding: .utf8)
        else { return item.previewText }
        return text.replacingOccurrences(of: "\u{FFFC}", with: "")
    }

    /// Metnin .txt dosyası. Uzun düz metinde zaten var; diğerlerinde ilk istendiğinde (kart
    /// sürüklenirken veya AI'a toplu sorarken) yazılır, kopyalama sırasında ek iş çıkmaz.
    /// Öğenin kendi klasöründe durduğu için öğeyle birlikte silinir.
    func textFileURL(for item: ClipboardItem) -> URL? {
        if let exportURL = exportURL(for: item), exportURL.pathExtension == "txt" { return exportURL }
        guard item.kind != .image, let text = fullText(for: item), !text.isEmpty else { return nil }

        // Ayrı alt klasör: pano biçimlerinin dosya adlarıyla çakışmasın.
        let textFolder = folder(for: item).appending(path: "text", directoryHint: .isDirectory)
        let url = textFolder.appending(path: "\(ClipboardProcessor.fileBaseName(from: text)).txt")
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { return url }
        do {
            try FileManager.default.createDirectory(at: textFolder, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    // MARK: - Yeni kopyalama

    /// İzleyiciden gelir. İşleme ve diske yazma arka planda; liste sonra güncellenir.
    func capture(_ snapshot: ClipboardSnapshot) {
        let id = UUID()
        let wordLimit = AppSettings.shared.clipboardWordLimit

        Task {
            guard let processed = await ClipboardProcessor.process(snapshot, id: id, wordLimit: wordLimit) else { return }
            await add(processed)
        }
    }

    /// Düzenleme sonrası: içerik yeniden işlenir (dosyalar, `.txt/.rtf/.rtfd`, parmak izi),
    /// eski öğenin yerini alır, en üste çıkar ve panoya kopyalanır.
    func saveEdit(of original: ClipboardItem, data: [String: Data]) async {
        let snapshot = ClipboardSnapshot(data: data, sourceBundleID: original.sourceBundleID)
        let wordLimit = AppSettings.shared.clipboardWordLimit
        guard let processed = await ClipboardProcessor.process(snapshot, id: UUID(), wordLimit: wordLimit) else { return }

        delete([original])
        let item = await add(processed)
        // Düzenlenen iğneli kart iğnesini ve ismini kaybetmesin.
        update(item.id) {
            $0.pinnedAt = $0.pinnedAt ?? original.pinnedAt
            $0.name = $0.name ?? original.name
        }
        copyToPasteboard(item)
    }

    /// İşlenmiş içeriği diske yazar ve listenin başına ekler.
    /// Aynısı zaten varsa yeni öğe eklenmez, mevcut olan en başa alınır (parmak izi karşılaştırması).
    @discardableResult
    private func add(_ processed: ProcessedClip) async -> ClipboardItem {
        if let index = items.firstIndex(where: { $0.contentHash == processed.item.contentHash }) {
            moveToTop(at: index)
            return items[0]
        }

        let folder = directory.appending(path: processed.item.id.uuidString, directoryHint: .isDirectory)
        var item = processed.item
        let didWriteExport = await Self.write(processed, to: folder)

        // Sadece HTML'i olan biçimli metin: .rtf çevirisi WebKit gerektirdiği için ana iş parçacığında.
        if case .htmlToRTF(let name, let html) = processed.export {
            let rtf = Self.convertHTMLToRTF(html)
            if let rtf { await Self.writeFile(rtf, to: folder.appending(path: name)) }
            if rtf == nil { item.exportFileName = nil }
        } else if !didWriteExport {
            item.exportFileName = nil
        }

        withAnimation(.snappy(duration: 0.2)) {
            items.insert(item, at: 0)
        }
        trimToLimit()
        scheduleSave()
        return item
    }

    /// Öğenin belirli bir pano biçimindeki ham verisi (düzenleyici için).
    func representationData(for item: ClipboardItem, type: String) -> Data? {
        guard let fileName = item.representations[type] else { return nil }
        return try? Data(contentsOf: folder(for: item).appending(path: fileName))
    }

    // MARK: - Kullanıcı eylemleri

    /// Öğeyi tüm biçimleriyle panoya geri koyar (biçimlendirme ve görseller korunur).
    func copyToPasteboard(_ item: ClipboardItem) {
        let folder = folder(for: item)
        let pasteboardItem = NSPasteboardItem()

        for (type, fileName) in item.representations {
            guard let data = try? Data(contentsOf: folder.appending(path: fileName)) else { continue }
            pasteboardItem.setData(data, forType: NSPasteboard.PasteboardType(type))
        }
        // Eski uygulamalar görseli TIFF olarak bekler. TIFF büyük ve üretmesi yavaş olduğu için
        // hemen üretilmez; bir uygulama gerçekten TIFF isterse o anda PNG'den üretilir.
        if let pngFile = item.representations[TypeID.png], item.representations[TypeID.tiff] == nil {
            let provider = LazyTIFFProvider(pngURL: folder.appending(path: pngFile))
            pasteboardItem.setDataProvider(provider, forTypes: [.tiff])
            tiffProvider = provider
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([pasteboardItem])
        // Bu bizim yazmamız; izleyici yeni kopyalama sanmasın.
        ClipboardMonitor.shared.ignoreCurrentChange()

        if let index = items.firstIndex(where: { $0.id == item.id }) {
            moveToTop(at: index)
        }
    }

    func delete(_ removed: [ClipboardItem]) {
        let ids = Set(removed.map(\.id))
        withAnimation(.snappy(duration: 0.2)) {
            items.removeAll { ids.contains($0.id) }
        }
        Self.removeFolders(removed.map(folder(for:)))
        scheduleSave()
    }

    // MARK: - İğne ve isim

    /// `false`: iğneler dolu, iğnelenmedi. İğnesi kalkan 50'nin dışındaysa sıradaki kopyada silinir.
    @discardableResult
    func togglePin(_ item: ClipboardItem) -> Bool {
        if !item.isPinned, items.count(where: \.isPinned) >= Self.maxPins { return false }
        withAnimation(.snappy(duration: 0.2)) {
            update(item.id) {
                $0.pinnedAt = item.isPinned ? nil : .now
                $0.name = nil
            }
        }
        return true
    }

    /// İğnelilerin sırası iğnelenme anına göre; sıra değişince anlar yeni sıraya göre dağıtılır. `false`: değişmedi.
    @discardableResult
    func movePins(_ ids: [ClipboardItem.ID], onto target: ClipboardItem.ID) -> Bool {
        let pinned = ClipboardFilter(pinnedOnly: true).apply(to: items)
        guard let order = PinOrder.moving(ids, onto: target, in: pinned.map(\.id)) else { return false }
        withAnimation(.snappy(duration: 0.25)) {
            for (id, date) in zip(order, pinned.map(\.pinnedAt)) {
                update(id) { $0.pinnedAt = date }
            }
        }
        return true
    }

    /// Boş isim, isimsiz demek.
    func setName(_ name: String, of id: ClipboardItem.ID) {
        update(id) { $0.name = name.isEmpty ? nil : name }
    }

    private func update(_ id: ClipboardItem.ID, _ change: (inout ClipboardItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
        scheduleSave()
    }

    // MARK: - Liste bakımı

    private func moveToTop(at index: Int) {
        var item = items[index]
        item.date = .now
        withAnimation(.snappy(duration: 0.2)) {
            items.remove(at: index)
            items.insert(item, at: 0)
        }
        scheduleSave()
    }

    /// 50 öğe ve 200 MB sınırı: hangisi önce aşılırsa en eskiden başlayarak silinir.
    private func trimToLimit() {
        let kept = Self.withinLimits(items)
        guard kept.count < items.count else { return }
        let keptIDs = Set(kept.map(\.id))
        let removed = items.filter { !keptIDs.contains($0.id) }
        items = kept
        Self.removeFolders(removed.map(folder(for:)))
    }

    /// İğneliler hep kalır ve sayılmaz. En yeni öğe de her zaman kalır.
    nonisolated static func withinLimits(_ items: [ClipboardItem]) -> [ClipboardItem] {
        var count = 0
        var totalBytes = 0
        var isFull = false
        return items.filter { item in
            if item.isPinned { return true }
            if isFull { return false }
            count += 1
            totalBytes += item.byteSize ?? 0
            isFull = count > 1 && (count > maxItems || totalBytes > maxTotalBytes)
            return !isFull
        }
    }

    // MARK: - Disk (arka plan)

    /// Pano biçimlerini ve dışa aktarma dosyasını yazar. Dışa aktarma yazıldıysa `true`.
    @concurrent
    nonisolated private static func write(_ processed: ProcessedClip, to folder: URL) async -> Bool {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (fileName, data) in processed.representationFiles {
            try? data.write(to: folder.appending(path: fileName), options: .atomic)
        }

        switch processed.export {
        case .file(let name, let data):
            return (try? data.write(to: folder.appending(path: name), options: .atomic)) != nil
        case .rtfd(let name, let flatRTFD):
            guard let string = NSAttributedString(rtfd: flatRTFD, documentAttributes: nil),
                  let wrapper = try? string.fileWrapper(
                      from: NSRange(location: 0, length: string.length),
                      documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd]
                  )
            else { return false }
            return (try? wrapper.write(to: folder.appending(path: name), options: .atomic, originalContentsURL: nil)) != nil
        case .htmlToRTF:
            return true // Ana iş parçacığında ayrıca yazılır.
        case nil:
            return false
        }
    }

    @concurrent
    nonisolated private static func writeFile(_ data: Data, to url: URL) async {
        try? data.write(to: url, options: .atomic)
    }

    private static func convertHTMLToRTF(_ html: Data) -> Data? {
        guard let string = try? NSAttributedString(
            data: html,
            options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue],
            documentAttributes: nil
        ) else { return nil }
        return try? string.data(
            from: NSRange(location: 0, length: string.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
    }

    private static func removeFolders(_ folders: [URL]) {
        Task.detached(priority: .utility) {
            for folder in folders {
                try? FileManager.default.removeItem(at: folder)
            }
        }
    }

    // MARK: - Kalıcılık

    private func load() {
        guard let data = try? Data(contentsOf: historyURL),
              let stored = try? JSONDecoder().decode([ClipboardItem].self, from: data)
        else { return }
        items = Self.withinLimits(stored)
    }

    /// Geçmişte kaydı olmayan klasörleri temizler (ör. uygulama yazarken kapandıysa).
    private func removeOrphanFolders() {
        let known = Set(items.map(\.id.uuidString))
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey]
        )) ?? []
        let orphans = contents.filter { url in
            (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                && !known.contains(url.lastPathComponent)
        }
        Self.removeFolders(orphans)
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let data = try? JSONEncoder().encode(items) else { return }
            await Self.writeFile(data, to: historyURL)
        }
    }
}
