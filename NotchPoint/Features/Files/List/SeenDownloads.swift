//
//  SeenDownloads.swift
//  NotchPoint
//

import Foundation

/// Hangi inen dosyaların "yeni" olduğu: indikten sonra açılmamış, sürüklenmemiş, önizlenmemiş olanlar.
/// İlk çalıştırmadan önce inenler yeni sayılmaz.
@Observable
final class SeenDownloads {
    private struct Stored: Codable {
        var since: Date
        /// Dokunulan dosyaların indirilme anları. Yol değil: dosya taşınsa ya da adı değişse de aynı kalır.
        var seen: Set<Date>
    }

    private var stored: Stored
    @ObservationIgnored private let fileURL = AppSupport.directory.appending(path: "seen-downloads.json")

    init() {
        if let data = try? Data(contentsOf: fileURL), let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            self.stored = stored
        } else {
            stored = Stored(since: .now, seen: [])
            save()
        }
    }

    func isNew(_ date: Date) -> Bool {
        date > stored.since && !stored.seen.contains(date)
    }

    func markSeen(_ date: Date) {
        guard isNew(date) else { return }
        stored.seen.insert(date)
        save()
    }

    /// Şimdiye kadar inenlerin hepsi görüldü; tek tek tutulan kayıtlara gerek kalmaz.
    func markAllSeen() {
        stored = Stored(since: .now, seen: [])
        save()
    }

    private func save() {
        try? JSONEncoder().encode(stored).write(to: fileURL, options: .atomic)
    }
}
