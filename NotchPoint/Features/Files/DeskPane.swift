//
//  DeskPane.swift
//  NotchPoint
//

import SwiftUI
import UniformTypeIdentifiers

/// Bir desk'in içeriği. Üzerine dosya bırakılınca kısayolu eklenir (kopyalanmaz);
/// başka bir desk'ten bırakılan öğe ise taşınır.
/// Dosyalar dışarı her yere sürüklenebilir; klasörler sadece desk'ler arasında taşınır.
/// Panel içinde desk'ten klasöre aktarım yoktur.
struct DeskPane: View {
    @Environment(FilesBrowser.self) private var browser

    let deskID: UUID
    let selection: URL?
    let actions: FileActions
    let emptyHint: String
    /// İki desk yan yana açıkken hangisinin hangisi olduğunu göstermek için.
    var title: String? = nil

    @State private var isDropTargeted = false
    /// Bırakılan öğenin yerine uçan küçük resmi ("hayalet"). Uçuş bitene kadar asıl hücre gizli.
    @State private var landing: DeskLanding?
    /// Hayaletin ineceği hücrenin çerçevesi. Sadece inen öğe için yazılır (kaydırırken her
    /// hücre için durum güncellenip görünüm baştan çizilmesin).
    @State private var landingTarget: CGRect?
    @State private var paneSize: CGSize = .zero

    private let spacing: CGFloat = 6

    /// Sistem sürükleme simgesini bırakmadan biraz sonra kaldırıyor; hayalet o arada simgenin
    /// üstünde bekler, simge gidince uçar (yoksa bir an iki kopya görünüyordu).
    /// 150 ms uzun geldi (kullanıcı: arkadaki daha az beklemeli).
    private static let landingPause: Duration = .milliseconds(50)
    /// Uçuş: 0,35 sn fazla hızlıydı, animasyon gibi hissettirmiyordu.
    private static let landingAnimation = Animation.spring(duration: 0.55, bounce: 0.12)
    /// `FileCell` içindeki küçük resim: üstten 4 pt dolgu, 46 pt boyut.
    private static let thumbnailInset: CGFloat = 4
    private static let thumbnailSize: CGFloat = 46

    private var coordinateSpaceName: String { "desk-\(deskID)" }

    var body: some View {
        let items = browser.desks.items(in: deskID)

        VStack(alignment: .leading, spacing: 2) {
            if let title {
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.top, 5)
            }

            if items.isEmpty {
                FilesEmptyState(symbol: "tray", text: emptyHint)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: FileCell.size.width), spacing: spacing)],
                        spacing: spacing
                    ) {
                        ForEach(items) { item in
                            cell(for: item)
                        }
                    }
                    .padding(4)
                }
                .scrollIndicators(.never)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Bırakma noktası da hücre çerçeveleri de bu koordinat düzleminde.
        .coordinateSpace(.named(coordinateSpaceName))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { paneSize = $0 }
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(.white.opacity(isDropTargeted ? 0.08 : 0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isDropTargeted ? Color.accentColor : .white.opacity(0.08),
                    style: StrokeStyle(lineWidth: 1, dash: isDropTargeted ? [] : [4, 3])
                )
        )
        .overlay(alignment: .topLeading) {
            if let landing {
                FileThumbnail(item: landing.file, size: Self.thumbnailSize)
                    .frame(width: Self.thumbnailSize, height: Self.thumbnailSize)
                    .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                    .position(landing.position)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: DeskDropItem.self) { items, location in
            let arrived = DeskDrag.handleDrop(items, into: deskID, store: browser.desks)
            land(arrived.first, at: location)
            return !items.isEmpty
        } isTargeted: { isDropTargeted = $0 }
        // Dosyalar arada taşınmış olabilir; desk her açıldığında konumları tazele.
        .task(id: deskID) {
            browser.desks.refresh(deskID)
        }
    }

    @ViewBuilder
    private func cell(for item: DeskItem) -> some View {
        if let file = item.file {
            let space = coordinateSpaceName
            FileCell(item: file, isSelected: selection == file.url)
                .fileInteractions(file, actions: dragActions(for: item.entryID))
                .opacity(landing?.entryID == item.entryID ? 0 : 1)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { frame in
                    if landing?.entryID == item.entryID { landingTarget = frame }
                }
        } else {
            missingCell(item)
        }
    }

    // MARK: - İniş animasyonu

    /// Hayalet bırakılan noktada (sistemin sürükleme simgesinin üstünde) belirir, kısa bir an
    /// bekler, sonra hücrenin yerine uçar; varınca asıl hücre görünür. Birden çok öğe
    /// bırakılırsa sadece ilki uçar, diğerleri normal eklenir.
    private func land(_ entryID: UUID?, at location: CGPoint) {
        guard let entryID,
              let file = browser.desks.items(in: deskID).first(where: { $0.entryID == entryID })?.file
        else { return }

        landingTarget = nil
        landing = DeskLanding(entryID: entryID, file: file, position: location)

        Task {
            try? await Task.sleep(for: Self.landingPause)
            guard landing?.entryID == entryID else { return }

            // Hücre görünür alanda değilse (desk kaydırılmış) uçacak yer yok: sadece solarak eklenir.
            guard let target = landingTarget, target.minY >= 0, target.maxY <= paneSize.height else {
                withAnimation(.snappy(duration: 0.2)) { landing = nil }
                return
            }

            let destination = CGPoint(x: target.midX, y: target.minY + Self.thumbnailInset + Self.thumbnailSize / 2)
            withAnimation(Self.landingAnimation) {
                landing?.position = destination
            } completion: {
                // Hayalet tam hücrenin küçük resminin üstünde: animasyonsuz yer değiştirir.
                guard landing?.entryID == entryID else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { landing = nil }
            }
        }
    }

    private func dragActions(for entryID: UUID) -> FileActions {
        var cellActions = actions
        cellActions.dragProvider = { [deskID] file in
            DeskDrag.provider(for: file, entryID: entryID, deskID: deskID)
        }
        return cellActions
    }

    /// Asıl dosya silinmiş: soluk gösterilir, sadece kısayol kaldırılabilir.
    private func missingCell(_ item: DeskItem) -> some View {
        VStack(spacing: 4) {
            Image(systemName: "questionmark.folder")
                .font(.system(size: 28, weight: .light))
                .frame(width: 46, height: 46)
            Text(item.name)
                .font(.system(size: 10))
                .lineLimit(1)
                .truncationMode(.middle)
            Text(loc("bulunamadı"))
                .font(.system(size: 9))
        }
        .foregroundStyle(.white.opacity(0.35))
        .padding(4)
        .frame(width: FileCell.size.width, height: FileCell.size.height)
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .contextMenu {
            Button(loc("Desk'ten Kaldır")) {
                browser.desks.remove(entryID: item.entryID, from: deskID)
            }
        }
    }
}

/// Desk'e inen öğenin hayaleti: hangi kayıt, hangi dosya, şu an nerede.
private struct DeskLanding {
    let entryID: UUID
    let file: FileItem
    var position: CGPoint
}
