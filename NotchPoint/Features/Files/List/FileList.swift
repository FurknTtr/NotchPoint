//
//  FileList.swift
//  NotchPoint
//

import SwiftUI

/// Soldaki liste: küçük resim, ad ve sağda kısa bilgi (ne zaman indi / açıldı ya da hangi klasörde).
struct FileList: View {
    let items: [FileItem]
    let selection: URL?
    let actions: FileActions
    let detail: (FileItem) -> String
    var isNew: (FileItem) -> Bool = { _ in false }
    /// Satırın üstüne gelince çıkan +; hiç desk yoksa `nil`.
    var quickAdd: QuickAdd?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(items) { item in
                        FileRow(item: item, detail: detail(item), isNew: isNew(item), isSelected: selection == item.url, quickAdd: quickAdd)
                            .id(item.url)
                            .fileInteractions(item, actions: actions)
                    }
                }
            }
            .scrollIndicators(.never)
            .onChange(of: selection) { _, url in
                guard let url, items.contains(where: { $0.url == url }) else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(url) }
            }
        }
    }
}

/// Dosyayı sürüklemeden, listeye en yakın açık desk'e ekleme.
struct QuickAdd {
    let deskName: String
    let contains: (FileItem) -> Bool
    let add: (FileItem) -> Void
}

private struct FileRow: View {
    let item: FileItem
    let detail: String
    let isNew: Bool
    let isSelected: Bool
    let quickAdd: QuickAdd?

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 7) {
            FileThumbnail(item: item, size: 24)

            Text(item.name)
                .font(.system(size: 11, weight: isNew ? .semibold : .regular))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 4)

            if isHovered, let quickAdd {
                addButton(quickAdd)
            }

            if isNew {
                Circle()
                    .fill(.green)
                    .frame(width: 6, height: 6)
            }

            if item.isDirectory {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.35))
            } else {
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 64, alignment: .trailing)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 29)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(.white.opacity(isSelected ? 0.16 : isHovered ? 0.07 : 0))
        )
        .contentShape(RoundedRectangle(cornerRadius: 7))
        .onHover { isHovered = $0 }
        .help(item.name)
    }

    /// +, zaten içindeyse onay işareti.
    private func addButton(_ quickAdd: QuickAdd) -> some View {
        let isAdded = quickAdd.contains(item)
        return Button {
            withAnimation(.snappy) { quickAdd.add(item) }
        } label: {
            Image(systemName: isAdded ? "checkmark" : "plus")
                .font(.system(size: 9, weight: .heavy))
                .foregroundStyle(.white.opacity(0.85))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 18, height: 18)
                .background(Circle().fill(.white.opacity(0.15)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isAdded)
        .help(isAdded ? loc("\(quickAdd.deskName) içinde") : loc("Ekle: \(quickAdd.deskName)"))
    }
}

extension Date {
    /// Listede yer kaplamayan geçen süre: "şimdi", "5 dk", "3 sa", "dün", "6 gün".
    func shortAge(now: Date = .now) -> String {
        let minutes = Int(now.timeIntervalSince(self) / 60)
        let days = Calendar.current.dateComponents(
            [.day], from: Calendar.current.startOfDay(for: self), to: Calendar.current.startOfDay(for: now)
        ).day ?? 0

        return switch (days, minutes) {
        case (_, ..<1): loc("şimdi")
        case (_, ..<60): loc("\(minutes) dk")
        case (..<1, _): loc("\(minutes / 60) sa")
        case (1, _): loc("dün")
        default: loc("\(days) gün")
        }
    }
}
