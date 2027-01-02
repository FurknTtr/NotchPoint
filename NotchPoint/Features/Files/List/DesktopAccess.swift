//
//  DesktopAccess.swift
//  NotchPoint
//

import SwiftUI

/// Masaüstü izni yokken Spotlight oradaki dosyaları hata vermeden gizler; ekran görüntüleri de Son kullanılanlar'a
/// düşmez. macOS izni pencere açtırmadan soran bir yol vermediği için eksiklik sonuçlardan anlaşılır: Masaüstü boş
/// değil ama sonuçlarda oradan hiç dosya yok. Yanılırsa (oradaki hiçbir dosya kullanılmamışsa) basınca satır kalkar.
@Observable
final class DesktopAccess {
    private(set) var isMissing = false
    /// Kullanıcı "İzin Verme" demiş; macOS bir daha sormaz, Sistem Ayarları'ndan açılır.
    private(set) var isDenied = false

    @ObservationIgnored var onGranted: (() -> Void)?
    /// Bu açılışta okunabildi.
    @ObservationIgnored private var isConfirmed = false
    @ObservationIgnored private var isReading = false

    /// Son kullanılanlar sorgusunun sonuçlarıyla.
    func update(from urls: [URL]) async {
        let isHidden = await Self.isHidden(from: urls)
        isMissing = isHidden && !isConfirmed
    }

    /// İzni sordurur; cevap verilmişse pencere açılmaz.
    func request() {
        guard !isReading else { return }
        isReading = true
        Task {
            let error = await Self.read()
            isReading = false
            isDenied = error.map(FolderModel.isPermissionError) ?? false
            guard error == nil else { return }
            isConfirmed = true
            isMissing = false
            onGranted?()
        }
    }

    /// Reddedilmişken Sistem Ayarları'ndan açıldı mı (reddedilmiş izin yeniden sorulmaz).
    func recheckIfDenied() {
        if isDenied { request() }
    }

    /// Klasörün kendi bilgisi (öğe sayısı) izin istemez, içini okumak ister.
    @concurrent
    nonisolated private static func isHidden(from urls: [URL]) async -> Bool {
        let desktop = FileLocations.desktop.normalizedPath
        guard !urls.contains(where: { $0.normalizedPath.hasPrefix(desktop + "/") }) else { return false }
        var info = stat()
        guard stat(desktop, &info) == 0 else { return false }
        // Her klasörde 2 fazla; `.DS_Store` ve `.localized` da dosya sayılmaz.
        return info.st_nlink > 4
    }

    @concurrent
    nonisolated private static func read() async -> Error? {
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: FileLocations.desktop.normalizedPath)
            return nil
        } catch {
            return error
        }
    }
}

/// Son kullanılanlar'ın üstünde, Masaüstü izni yokken.
struct DesktopAccessRow: View {
    let access: DesktopAccess
    let openSettings: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock")
                .font(.system(size: 11))
                .accessibilityHidden(true)
            Text(loc("Masaüstü gizli"))
                .font(.system(size: 11))
                .lineLimit(1)
            Spacer(minLength: 4)
            Button(access.isDenied ? loc("Ayarlar") : loc("İzin ver")) {
                if access.isDenied { openSettings() } else { access.request() }
            }
            .buttonStyle(RowButtonStyle(isPill: true))
            .quickHint(
                access.isDenied
                    ? loc("Sistem Ayarları'nda izin ver")
                    : loc("Ekran görüntüleri ve Masaüstü'ndeki dosyalar da burada çıksın"),
                alignment: .trailing, maxWidth: 190
            )
        }
        .foregroundStyle(.white.opacity(0.5))
        .padding(.leading, 9)
        .padding(.trailing, 3)
        .frame(height: 30)
        .background(Capsule().fill(.white.opacity(0.06)))
        // İpucu alttaki listenin altında kalmasın.
        .zIndex(1)
    }
}
