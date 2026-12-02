//
//  DeskDrag.swift
//  NotchPoint
//

import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// Desk'ler arası taşıma için iç sürükleme tipi. Sadece bu uygulama içinde görünür.
    nonisolated static let deskEntry = UTType(exportedAs: "com.furkn.NotchPoint.desk-entry")
    /// "Bu sürükleme bizim panelden başladı" işareti. Sadece bu uygulama içinde görünür.
    nonisolated static let inPanelDrag = UTType(exportedAs: "com.furkn.NotchPoint.in-panel-drag")
}

/// Desk'ten sürüklenen öğenin hangi desk'teki hangi kayıt olduğu.
nonisolated struct DeskDragPayload: Codable {
    let deskID: UUID
    let entryID: UUID
}

/// Panel içi sürüklemeler için hızlı yol.
///
/// Normalde bırakılan öğenin ne olduğu `NSItemProvider`'dan asenkron okunur (~100–200 ms).
/// Sürükleme bizim panelden başladıysa hangi dosya olduğunu zaten biliyoruz: başlarken not
/// alıp sağlayıcıya iç bir işaret ekliyoruz. Bırakmada işaret varsa not beklemeden kullanılır.
/// İşaret yoksa (Finder vb.) not silinir ve normal asenkron yol çalışır; böylece iptal edilmiş
/// bir sürüklemeden kalan not asla yanlış bir bırakmaya uygulanmaz.
enum InPanelDrag {
    struct DeskSource {
        let deskID: UUID
        let entryID: UUID
    }

    private static var file: FileItem?
    private static var deskSource: DeskSource?

    /// Sürükleme başlarken çağrılır: öğeyi not alır ve sağlayıcıya iç işareti ekler.
    static func begin(_ provider: NSItemProvider, file: FileItem, deskSource: DeskSource? = nil) {
        self.file = file
        self.deskSource = deskSource
        provider.registerDataRepresentation(
            forTypeIdentifier: UTType.inPanelDrag.identifier,
            visibility: .ownProcess
        ) { completion in
            completion(Data(), nil)
            return nil
        }
    }

    /// Bırakma bizim panelden başlayan sürüklemeyse notu döner. Her durumda not temizlenir.
    static func take(from providers: [NSItemProvider]) -> (file: FileItem, deskSource: DeskSource?)? {
        defer {
            file = nil
            deskSource = nil
        }
        let isOurs = providers.contains { $0.hasItemConformingToTypeIdentifier(UTType.inPanelDrag.identifier) }
        guard isOurs, let file else { return nil }
        return (file, deskSource)
    }
}

enum DeskDrag {
    /// Klasör, arama ve "Son" şeridindeki öğeler için: gerçek dosya URL'si (kopya oluşturulmaz).
    static func provider(for file: FileItem) -> NSItemProvider {
        let provider = NSItemProvider(object: file.url as NSURL)
        InPanelDrag.begin(provider, file: file)
        return provider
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

        InPanelDrag.begin(provider, file: file, deskSource: .init(deskID: deskID, entryID: entryID))
        return provider
    }

    /// Desk'e bırakılan öğeleri işler: başka desk'ten geliyorsa taşır, değilse kısayol ekler.
    static func handleDrop(_ providers: [NSItemProvider], into deskID: UUID, store: DeskStore) {
        // Hızlı yol: panel içinden geldiyse beklemeden ekle/taşı.
        if let dragged = InPanelDrag.take(from: providers) {
            withAnimation(.snappy(duration: 0.2)) {
                if let source = dragged.deskSource {
                    store.move(entryID: source.entryID, from: source.deskID, to: deskID)
                } else {
                    store.add([dragged.file], to: deskID)
                }
            }
            return
        }

        // Normal yol: dışarıdan (Finder vb.) gelen sürükleme, veri asenkron okunur.
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.deskEntry.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.deskEntry.identifier) { data, _ in
                    guard let data, let payload = try? JSONDecoder().decode(DeskDragPayload.self, from: data) else {
                        return
                    }
                    Task { @MainActor in
                        withAnimation(.snappy(duration: 0.2)) {
                            store.move(entryID: payload.entryID, from: payload.deskID, to: deskID)
                        }
                    }
                }
            } else if provider.canLoadObject(ofClass: URL.self) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        withAnimation(.snappy(duration: 0.2)) {
                            store.add([url], to: deskID)
                        }
                    }
                }
            }
        }
    }
}
