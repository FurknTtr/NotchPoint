//
//  GeminiModelList.swift
//  NotchPoint
//

import Foundation

/// Gemini model listesi: AI sekmesi ve Ayarlar aynı listeyi kullanır.
///
/// `agy models` listeyi internetten alıyor, her seferinde ~2,5 sn sürüyor (ölçüldü, 2026-12-12).
/// Eskiden sadece bellekteydi: uygulama her açıldığında yeniden bekleniyor, Ayarlar ise her
/// açılışında baştan soruyordu. Şimdi diskte durur ve hemen gösterilir; bir günden eskiyse
/// arkada tazelenir, o sırada eski liste ekranda kalır.
@Observable
final class GeminiModelList {
    static let shared = GeminiModelList()
    private static let maxAge: TimeInterval = 24 * 60 * 60

    private(set) var options: [AIModelOption] = []
    private(set) var isRefreshing = false

    @ObservationIgnored private var fetchedAt: Date?
    @ObservationIgnored private let fileURL = AppSupport.directory.appending(path: "gemini-models.json")

    private struct Stored: Codable {
        var fetchedAt: Date
        var options: [AIModelOption]
    }

    private init() {
        guard let data = try? Data(contentsOf: fileURL),
              let stored = try? JSONDecoder().decode(Stored.self, from: data)
        else { return }
        options = stored.options
        fetchedAt = stored.fetchedAt
    }

    /// Liste yoksa veya eskiyse CLI'dan alır. CLI hata verirse eldeki liste kalır, bir sonraki
    /// çağrıda yeniden denenir. Aynı anda iki kez sorulmaz.
    func refreshIfNeeded() {
        guard !isRefreshing else { return }
        if !options.isEmpty, let fetchedAt, Date.now.timeIntervalSince(fetchedAt) < Self.maxAge { return }

        isRefreshing = true
        Task {
            let fresh = await AntigravityCLI.models()
            isRefreshing = false
            guard !fresh.isEmpty else { return }
            options = fresh
            fetchedAt = .now
            if let data = try? JSONEncoder().encode(Stored(fetchedAt: .now, options: fresh)) {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
    }
}
