//
//  FilesSettingsView.swift
//  NotchPoint
//

import AppKit
import SwiftUI

struct FilesSettingsView: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Form {
            Section(loc("Görünüm")) {
                PanelSizePicker(tab: .files)
            }

            favoritesSection
        }
        .formStyle(.grouped)
    }

    // MARK: - Klasörler listesi

    /// Çentikteki Klasörler listesinde görünecek klasörler: ekle, çıkar.
    private var favoritesSection: some View {
        let paths = settings.favoriteFolderPaths

        return Section {
            if paths.isEmpty {
                Text(loc("Listede klasör yok"))
                    .foregroundStyle(.secondary)
            }

            ForEach(paths, id: \.self) { path in
                favoriteRow(path: path)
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
            Text(loc("Klasörler listesi"))
        } footer: {
            Text(loc("Çentikteki Klasörler listesinde görünür. Takılı diskler kendiliğinden eklenir."))
                .foregroundStyle(.secondary)
        }
    }

    private func favoriteRow(path: String) -> some View {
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

            Button {
                settings.favoriteFolderPaths.removeAll { $0 == path }
            } label: {
                Image(systemName: "minus.circle")
            }
            .help(loc("Listeden çıkar"))
        }
        .buttonStyle(.borderless)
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

    /// Ev klasörünü "~" ile kısaltır.
    private func displayPath(_ url: URL) -> String {
        let path = url.normalizedPath
        let home = FileManager.default.homeDirectoryForCurrentUser.normalizedPath
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}
