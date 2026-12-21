//
//  FilesShared.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Dosyalar sekmesinde klavye odağının nerede olduğu.
enum FilesFocus: Hashable {
    case browser, search
}

/// Soldaki liste ve desk'ler için ortak dosya eylemleri.
struct FileActions {
    var select: (FileItem) -> Void
    var activate: (FileItem) -> Void
    var preview: (FileItem) -> Void
    /// Sadece listede dolu: sağ tıkta sürüklemeden desk'e ekleme.
    var deskTargets: [Desk] = []
    var addToDesk: (FileItem, UUID) -> Void = { _, _ in }
    /// Sadece desk içindeki öğelerde dolu: sağ tık menüsüne "Point'ten Çıkar" ekler.
    var removeFromDesk: ((FileItem) -> Void)? = nil
    /// Sürüklenen veri. Varsayılan: gerçek dosya URL'si (kopya oluşturulmaz) + panel içi işareti.
    var dragProvider: (FileItem) -> NSItemProvider = { DeskDrag.provider(for: $0) }
}

extension View {
    /// Tık / çift tık / sürükleme / sağ tık menüsü — her yerde aynı davranış.
    func fileInteractions(_ item: FileItem, actions: FileActions) -> some View {
        self
            .onTapGesture(count: 2) { actions.activate(item) }
            .onTapGesture { actions.select(item) }
            .onDrag {
                actions.dragProvider(item)
            }
            .contextMenu {
                Button(loc("Aç")) { NSWorkspace.shared.open(item.url) }
                Button(loc("Finder'da Göster")) {
                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                }
                Divider()
                Button("Quick Look") { actions.preview(item) }
                if !actions.deskTargets.isEmpty {
                    Divider()
                    Menu(loc("Desk'e ekle")) {
                        ForEach(actions.deskTargets) { desk in
                            Button(desk.name) { actions.addToDesk(item, desk.id) }
                        }
                    }
                }
                if let removeFromDesk = actions.removeFromDesk {
                    Divider()
                    Button(loc("Desk'ten Çıkar")) { removeFromDesk(item) }
                }
            }
    }
}

/// Küçük resim; hazır olana kadar sistem ikonunu gösterir.
struct FileThumbnail: View {
    let item: FileItem
    let size: CGFloat

    @State private var thumbnail: NSImage?

    init(item: FileItem, size: CGFloat) {
        self.item = item
        self.size = size
        // Önbellekteyse ilk karede küçük resim görünsün (ikon → resim titremesi olmasın).
        _thumbnail = State(initialValue: ThumbnailLoader.shared.cachedThumbnail(
            for: item,
            size: CGSize(width: size * 2, height: size * 2)
        ))
    }

    var body: some View {
        Image(nsImage: thumbnail ?? ThumbnailLoader.shared.icon(for: item))
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .task(id: item) {
                guard thumbnail == nil else { return }
                thumbnail = await ThumbnailLoader.shared.thumbnail(
                    for: item,
                    size: CGSize(width: size * 2, height: size * 2)
                )
            }
    }
}

struct FilesEmptyState: View {
    let symbol: String
    let text: String
    /// İsteğe bağlı düğme (ör. izin verilmeyen klasörde "Sistem Ayarları").
    var action: (title: String, run: () -> Void)? = nil

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .light))
            Text(text)
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
            if let action {
                Button(action.title, action: action.run)
                    .controlSize(.small)
                    .padding(.top, 4)
            }
        }
        .foregroundStyle(.white.opacity(0.5))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
