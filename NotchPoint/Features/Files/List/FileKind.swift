//
//  FileKind.swift
//  NotchPoint
//

import SwiftUI
import UniformTypeIdentifiers

/// Soldaki listenin tür filtresi.
enum FileKind: CaseIterable {
    case all, image, document, archive, folder

    var title: String {
        switch self {
        case .all: loc("Tümü")
        case .image: loc("Görseller")
        case .document: loc("Belgeler")
        case .archive: loc("Arşivler")
        case .folder: loc("Klasörler")
        }
    }

    /// Uzantıya bakılır, diske gidilmez. Hiçbirine girmeyen dosyalar (ör. apk) sadece "Tümü"nde görünür.
    func matches(_ item: FileItem) -> Bool {
        if self == .all { return true }
        if self == .folder || item.isDirectory { return self == .folder && item.isDirectory }
        guard let type = UTType(filenameExtension: item.url.pathExtension) else { return false }
        let isArchive = type.conforms(to: .archive) || type.conforms(to: .diskImage)
        let isImage = type.conforms(to: .image) || type.conforms(to: .audiovisualContent)
        return switch self {
        case .image: isImage
        case .archive: isArchive
        case .document: !isImage && !isArchive && (type.conforms(to: .content) || type.conforms(to: .text))
        case .all, .folder: false
        }
    }
}

/// Başlıktaki huni: basınca türler açılır, seçilen yanında yazar.
struct FileKindMenu: View {
    @Binding var kind: FileKind
    /// Sadece klasörün içinde klasörler de listelenir.
    let hasFolders: Bool

    var body: some View {
        Menu {
            Picker(loc("Göster"), selection: $kind) {
                ForEach(FileKind.allCases.filter { hasFolders || $0 != .folder }, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 10, weight: .semibold))
                if kind != .all {
                    Text(kind.title).font(.system(size: 10, weight: .semibold))
                }
            }
            .foregroundStyle(.white.opacity(kind == .all ? 0.85 : 1))
            .padding(.horizontal, kind == .all ? 4 : 7)
            .frame(height: 20)
            .background(Capsule().fill(.white.opacity(kind == .all ? 0 : 0.15)))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(loc("Türe göre filtrele"))
    }
}
