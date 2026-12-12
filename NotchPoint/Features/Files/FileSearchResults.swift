//
//  FileSearchResults.swift
//  NotchPoint
//

import SwiftUI

/// Arama sonuçları: dosya adı + bulunduğu klasörün yolu.
struct FileSearchResults: View {
    let results: [FileItem]
    let isSearching: Bool
    let selection: URL?
    let actions: FileActions
    /// Desk modlarında dolu: her satıra "desk'e ekle" butonu koyar.
    /// Tek desk varsa doğrudan ekler, iki desk varsa hangisine ekleneceğini sorar.
    var deskTargets: [Desk] = []
    var addToDesk: (FileItem, UUID) -> Void = { _, _ in }
    var isInDesk: (FileItem, UUID) -> Bool = { _, _ in false }

    var body: some View {
        if results.isEmpty {
            if isSearching {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                FilesEmptyState(symbol: "magnifyingglass", text: loc("Sonuç yok"))
            }
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(results) { item in
                            row(for: item)
                                .id(item.url)
                                .fileInteractions(item, actions: actions)
                        }
                    }
                }
                .scrollIndicators(.never)
                .onChange(of: selection) { _, url in
                    guard let url, results.contains(where: { $0.url == url }) else { return }
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(url) }
                }
            }
        }
    }

    private func row(for item: FileItem) -> some View {
        HStack(spacing: 8) {
            FileThumbnail(item: item, size: 22)

            Text(item.name)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 12)

            Text(location(of: item))
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
                .truncationMode(.head)

            if !deskTargets.isEmpty {
                addControl(for: item)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(selection == item.url ? .white.opacity(0.16) : .clear)
        )
        .contentShape(RoundedRectangle(cornerRadius: 6))
    }

    // MARK: - Desk'e ekle

    @ViewBuilder
    private func addControl(for item: FileItem) -> some View {
        let addedEverywhere = deskTargets.allSatisfy { isInDesk(item, $0.id) }

        if deskTargets.count == 1, let desk = deskTargets.first {
            Button {
                addToDesk(item, desk.id)
            } label: {
                addIcon(added: addedEverywhere)
            }
            .buttonStyle(.plain)
            .disabled(addedEverywhere)
            .help(addedEverywhere ? loc("\(desk.name) içinde") : loc("\(desk.name)'e ekle"))
        } else {
            Menu {
                ForEach(deskTargets) { desk in
                    let added = isInDesk(item, desk.id)
                    Button {
                        addToDesk(item, desk.id)
                    } label: {
                        Label(desk.name, systemImage: added ? "checkmark" : "plus")
                    }
                    .disabled(added)
                }
            } label: {
                addIcon(added: addedEverywhere)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(loc("Desk'e ekle"))
        }
    }

    private func addIcon(added: Bool) -> some View {
        Image(systemName: added ? "checkmark.circle.fill" : "plus.circle")
            .font(.system(size: 13))
            .foregroundStyle(added ? Color.green : .white.opacity(0.7))
            .frame(width: 20, height: 20)
            .contentShape(Rectangle())
    }

    /// Dosyanın bulunduğu klasör, ev klasörü "~" ile kısaltılmış: "~ › Downloads › Belgeler".
    private func location(of item: FileItem) -> String {
        let parent = item.url.deletingLastPathComponent().normalizedPath
        let home = FileLocations.home.normalizedPath

        let components = parent.hasPrefix(home)
            ? ["~"] + parent.dropFirst(home.count).split(separator: "/").map(String.init)
            : parent.split(separator: "/").map(String.init)

        return components.joined(separator: " › ")
    }
}
