//
//  NewFile.swift
//  NotchPoint
//

import SwiftUI

/// Hapta oluşturulabilen dosya türleri. Ham değer uzantıdır.
nonisolated enum NewFileKind: String, CaseIterable, Identifiable, Sendable {
    case txt, docx, pdf, xlsx, pptx, md

    var id: String { rawValue }

    var title: String {
        switch self {
        case .txt: "TXT"
        case .docx: "Word"
        case .pdf: "PDF"
        case .xlsx: "Excel"
        case .pptx: "PPT"
        case .md: "MD"
        }
    }

    var color: Color {
        switch self {
        case .txt: Color(red: 0x5E / 255, green: 0x5E / 255, blue: 0x5E / 255)
        case .docx: Color(red: 0x18 / 255, green: 0x5F / 255, blue: 0xA5 / 255)
        case .pdf: Color(red: 0xA3 / 255, green: 0x2D / 255, blue: 0x2D / 255)
        case .xlsx: Color(red: 0x3B / 255, green: 0x6D / 255, blue: 0x11 / 255)
        case .pptx: Color(red: 0xC2 / 255, green: 0x55 / 255, blue: 0x1F / 255)
        case .md: Color(red: 0x53 / 255, green: 0x4A / 255, blue: 0xB7 / 255)
        }
    }

    /// Boş dosyanın içi. Düz metinler sıfır bayttır; ötekiler, uygulamalarının açabilmesi için `Blank/`'deki kalıptan
    /// gelir (`worker/point-deneme/bos-dosya.py` üretir).
    private func blankData() throws -> Data {
        switch self {
        case .txt, .md: return Data()
        case .docx, .pdf, .xlsx, .pptx:
            guard let url = Bundle.main.url(forResource: "Blank", withExtension: rawValue) else { throw CocoaError(.fileNoSuchFile) }
            return try Data(contentsOf: url)
        }
    }

    /// "Adsız", doluysa "Adsız 2", "Adsız 3"…
    private func fileName(_ number: Int) -> String {
        number == 1 ? "\(loc("Adsız")).\(rawValue)" : "\(loc("Adsız")) \(number).\(rawValue)"
    }

    /// Klasöre yeni bir dosya yazar; var olanın üstüne hiç yazmaz.
    /// `avoiding`: adı bu klasörde de boş olsun (dosya sonradan oraya taşınacak).
    private func write(to folder: URL, avoiding other: URL? = nil) throws -> URL {
        let data = try blankData()
        var number = 1
        while true {
            let url = folder.appending(path: fileName(number), directoryHint: .notDirectory)
            number += 1
            if let other, Self.exists(other.appending(path: url.lastPathComponent, directoryHint: .notDirectory)) { continue }
            do {
                try data.write(to: url, options: .withoutOverwriting)
                return url
            } catch CocoaError.fileWriteFileExists {
                continue
            }
        }
    }

    /// Yalnızca `lstat`: klasörün içini okumadığı için Masaüstü izni gerekmez.
    private static func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path(percentEncoded: false), &info) == 0
    }

    /// Arka planda: izin sorulurken yazma, kişi cevap verene kadar bekler.
    @concurrent
    func create(in folder: URL) async throws {
        _ = try write(to: folder)
    }

    // MARK: - Sürüklenecek dosya

    /// Sürüklenen dosyaların durduğu yer. Finder oradan taşır. Bir uygulamaya bırakılanı o uygulama okur; ne zaman
    /// bitirdiği bilinmediği için bir saat durur, sonra silinir.
    private static let stagingFolder = FileManager.default.temporaryDirectory.appending(path: "NotchPoint New Files", directoryHint: .isDirectory)
    static let stagingLifetime: TimeInterval = 60 * 60

    /// Her sürükleme kendi klasöründe: dosyanın adı hep temiz kalır.
    func stage(avoiding desktop: URL) throws -> URL {
        let folder = Self.stagingFolder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try write(to: folder, avoiding: desktop)
    }

    static func discard(_ staged: URL) {
        try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())
    }

    /// Süresi dolanları (ör. uygulama kapandığı için kalanları) siler.
    static func discardExpired() {
        let folders = (try? FileManager.default.contentsOfDirectory(at: stagingFolder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for folder in folders {
            let created = (try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            if Date.now.timeIntervalSince(created) >= stagingLifetime { try? FileManager.default.removeItem(at: folder) }
        }
    }
}

/// Haptaki dosya oluşturucunun durumu. Basınca dosya Masaüstü'nde oluşur, sürükleyince bırakılan yerde.
@Observable
final class NewFiles {
    /// Son denemenin neden olmadığı; sonraki başarılı işte kalkar.
    private(set) var problem: String?
    /// Sürüklenen tür; yerinde soluk durur.
    private(set) var dragged: NewFileKind?
    /// Sürüklerken imlecin ekrandaki yeri; pencereyi aradan çekmek için.
    @ObservationIgnored var onDragMove: ((NSPoint) -> Void)?
    @ObservationIgnored var desktop = FileLocations.desktop

    /// `true`: dosya Masaüstü'nde. macOS izni ilk kez burada, kişi basınca sorar.
    func createOnDesktop(_ kind: NewFileKind) async -> Bool {
        do {
            try await kind.create(in: desktop)
            problem = nil
            return true
        } catch CocoaError.fileWriteNoPermission {
            problem = loc("Masaüstü izni yok, sürükleyip bırakabilirsin")
        } catch {
            problem = loc("Dosya oluşturulamadı")
        }
        return false
    }

    /// Sürükleme başlarken dosya yazılır; olmazsa `nil`.
    func beginDrag(_ kind: NewFileKind) -> URL? {
        NewFileKind.discardExpired()
        guard let url = try? kind.stage(avoiding: desktop) else {
            problem = loc("Dosya oluşturulamadı")
            return nil
        }
        problem = nil
        dragged = kind
        return url
    }

    func endDrag(_ staged: URL, operation: NSDragOperation) {
        dragged = nil
        // Hiçbir yere bırakılmadı.
        guard !operation.isEmpty else { return NewFileKind.discard(staged) }
        Task {
            try? await Task.sleep(for: .seconds(NewFileKind.stagingLifetime))
            NewFileKind.discardExpired()
        }
    }
}
