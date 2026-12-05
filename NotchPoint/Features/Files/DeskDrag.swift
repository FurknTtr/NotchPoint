//
//  DeskDrag.swift
//  NotchPoint
//

import OSLog
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// Desk'ler arası taşıma için iç sürükleme tipi. Sadece bu uygulama içinde görünür.
    nonisolated static let deskEntry = UTType(exportedAs: "com.furkn.NotchPoint.desk-entry")
}

/// Desk'ten sürüklenen öğenin hangi desk'teki hangi kayıt olduğu.
nonisolated struct DeskDragPayload: Codable, Sendable, Transferable {
    let deskID: UUID
    let entryID: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .deskEntry)
    }
}

/// Desk'e bırakılan tek öğe: başka desk'ten gelen kayıt (taşınır) ya da dosya adresi (kısayol eklenir).
///
/// Bırakma `dropDestination` ile alınır: eski `onDrop` bu sistemde Finder'dan gelen sürüklemeyi
/// boş `NSItemProvider` olarak veriyordu (kayıtlı tip yok), desk'e hiçbir şey eklenmiyordu.
nonisolated enum DeskDropItem: Transferable {
    case entry(DeskDragPayload)
    case file(URL)

    static var transferRepresentation: some TransferRepresentation {
        // Sıra önemli: desk'teki dosya hem kaydı hem adresi taşır; kayıt gelirse taşınır, kopyalanmaz.
        ProxyRepresentation(importing: { (payload: DeskDragPayload) in DeskDropItem.entry(payload) })
        ProxyRepresentation(importing: { (url: URL) in DeskDropItem.file(url) })
    }
}

/// Panel içi sürüklemeler için hızlı yol: sürüklenen dosyanın bilgisi başlarken not alınır,
/// bırakılan adres aynıysa dosya bilgisi diskten yeniden okunmaz. Not sadece adres birebir
/// eşleşince kullanılır; iptal edilmiş bir sürüklemeden kalan not başka bir dosyaya uygulanmaz.
enum InPanelDrag {
    private static var file: FileItem?

    static func begin(file: FileItem) {
        self.file = file
    }

    /// Bırakılan adres not alınan dosyaysa onu döner. Her durumda not temizlenir.
    static func take(matching url: URL) -> FileItem? {
        defer { file = nil }
        guard let file, file.url.normalizedPath == url.normalizedPath else { return nil }
        return file
    }
}

/// GEÇİCİ: desk'e bırakma hatası için (düzeldiği doğrulanınca silinecek).
nonisolated let dropLog = Logger(subsystem: "com.furkn.NotchPoint", category: "desk-drop")

enum DeskDrag {
    /// Klasör, arama ve "Son" şeridindeki öğeler için: gerçek dosya URL'si (kopya oluşturulmaz).
    static func provider(for file: FileItem) -> NSItemProvider {
        InPanelDrag.begin(file: file)
        return NSItemProvider(object: file.url as NSURL)
    }

    /// Desk öğesi için sürükleme verisi:
    /// - Dosyalar (zip dahil): gerçek dosya URL'si → her uygulamaya bırakılabilir.
    /// - Klasörler: sadece iç tip → yalnızca başka bir desk'e taşınabilir, dışarı atılamaz.
    static func provider(for file: FileItem, entryID: UUID, deskID: UUID) -> NSItemProvider {
        let provider = file.isDirectory ? NSItemProvider() : NSItemProvider(object: file.url as NSURL)
        provider.suggestedName = file.name

        let payload = try? JSONEncoder().encode(DeskDragPayload(deskID: deskID, entryID: entryID))
        provider.registerDataRepresentation(
            forTypeIdentifier: UTType.deskEntry.identifier,
            visibility: .ownProcess
        ) { completion in
            completion(payload, nil)
            return nil
        }

        InPanelDrag.begin(file: file)
        return provider
    }

    /// Desk'e bırakılan öğeleri işler: başka desk'ten geliyorsa taşır, değilse kısayol ekler.
    static func handleDrop(_ items: [DeskDropItem], into deskID: UUID, store: DeskStore) {
        dropLog.notice("drop: \(items.count) item(s): \(String(describing: items), privacy: .public)")

        var files: [FileItem] = []
        var urls: [URL] = []
        withAnimation(.snappy(duration: 0.2)) {
            for item in items {
                switch item {
                case .entry(let payload):
                    store.move(entryID: payload.entryID, from: payload.deskID, to: deskID)
                case .file(let url):
                    // Panelden gelen dosyanın bilgisi hazır; dışarıdan geleninki diskten okunur.
                    if let file = InPanelDrag.take(matching: url) {
                        files.append(file)
                    } else {
                        urls.append(url)
                    }
                }
            }
            store.add(files, to: deskID)
            store.add(urls, to: deskID)
        }

        dropLog.notice("desk now has \(store.items(in: deskID).count) item(s)")
    }
}
