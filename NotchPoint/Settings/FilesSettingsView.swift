//
//  FilesSettingsView.swift
//  NotchPoint
//

import AppKit
import SwiftUI

struct FilesSettingsView: View {
    private let settings = AppSettings.shared

    var body: some View {
        let folder = settings.filesFolderURL

        Form {
            PanelSizeSection(tab: .files)

            Section {
                LabeledContent(loc("Klasör")) {
                    HStack(spacing: 6) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: folder.path(percentEncoded: false)))
                            .resizable()
                            .frame(width: 16, height: 16)
                        Text(displayPath(folder))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                HStack {
                    Spacer()
                    Button(loc("Varsayılana Dön")) {
                        settings.filesFolderPath = nil
                    }
                    .disabled(settings.filesFolderPath == nil)

                    Button(loc("Klasör Seç…"), action: chooseFolder)
                }
            } header: {
                Text(loc("Başlangıç klasörü"))
            } footer: {
                Text(loc("Varsayılan klasör İndirilenler. Alt klasörlere çentikteki panelden çift tıklayarak girebilirsin."))
                    .foregroundStyle(.secondary)
            }

            favoritesSection
        }
        .formStyle(.grouped)
    }

    // MARK: - Favoriler

    /// Konum menüsündeki favoriler: ekle, sil, sırala.
    private var favoritesSection: some View {
        let paths = settings.favoriteFolderPaths

        return Section {
            if paths.isEmpty {
                Text(loc("Favori klasör yok"))
                    .foregroundStyle(.secondary)
            }

            ForEach(Array(paths.enumerated()), id: \.element) { index, path in
                favoriteRow(path: path, index: index, count: paths.count)
            }

            HStack {
                Spacer()
                Button(loc("Varsayılanlara Dön")) {
                    settings.favoriteFolderPaths = AppSettings.defaultFavoritePaths
                }
                .disabled(paths == AppSettings.defaultFavoritePaths)

                Button(loc("Klasör Ekle…"), action: addFavorites)
            }
        } header: {
            Text(loc("Favori klasörler"))
        } footer: {
            Text(loc("Çentikteki üç nokta menüsünde bu sırayla görünür. Macintosh HD her zaman Konumlar altında yer alır."))
                .foregroundStyle(.secondary)
        }
    }

    private func favoriteRow(path: String, index: Int, count: Int) -> some View {
        let url = URL(filePath: path, directoryHint: .isDirectory)
        let location = FileLocations.location(for: url)
        let exists = FileManager.default.fileExists(atPath: path)

        return HStack(spacing: 8) {
            Image(systemName: location.symbol)
                .frame(width: 18)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 1) {
                Text(location.name)
                Text(exists ? displayPath(url) : loc("Klasör bulunamadı"))
                    .font(.caption)
                    .foregroundStyle(exists ? .secondary : Color.red)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            // Yukarı/aşağı okları üst üste tek blok: imleç sağa sola kaymadan sıralanır.
            VStack(spacing: 0) {
                Button {
                    moveFavorite(at: index, by: -1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 18, height: 12)
                        .contentShape(Rectangle())
                }
                .disabled(index == 0)
                .help(loc("Yukarı taşı"))

                Button {
                    moveFavorite(at: index, by: 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 18, height: 12)
                        .contentShape(Rectangle())
                }
                .disabled(index == count - 1)
                .help(loc("Aşağı taşı"))
            }

            Button {
                settings.favoriteFolderPaths.remove(at: index)
            } label: {
                Image(systemName: "minus.circle")
            }
            .help(loc("Favorilerden çıkar"))
        }
        .buttonStyle(.borderless)
    }

    private func moveFavorite(at index: Int, by offset: Int) {
        let target = index + offset
        guard settings.favoriteFolderPaths.indices.contains(target) else { return }
        settings.favoriteFolderPaths.swapAt(index, target)
    }

    private func addFavorites() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = loc("Ekle")

        guard panel.runModal() == .OK else { return }
        let newPaths = panel.urls
            .map(\.normalizedPath)
            .filter { !settings.favoriteFolderPaths.contains($0) }
        settings.favoriteFolderPaths.append(contentsOf: newPaths)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = settings.filesFolderURL
        panel.prompt = loc("Seç")

        if panel.runModal() == .OK, let url = panel.url {
            settings.filesFolderPath = url.path(percentEncoded: false)
        }
    }

    /// Ev klasörünü "~" ile kısaltır.
    private func displayPath(_ url: URL) -> String {
        let path = url.normalizedPath
        let home = FileManager.default.homeDirectoryForCurrentUser.normalizedPath
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}
