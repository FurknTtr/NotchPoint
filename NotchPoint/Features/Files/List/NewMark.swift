//
//  NewMark.swift
//  NotchPoint
//

import Foundation

/// Yeşil nokta ("yeni"): yeni inen dosyalarda ve yeni ekran görüntüsü / kayıtlarda. Dosya açılınca, sürüklenince,
/// önizlenince ya da desk'e eklenince kalkar; hiç dokunulmazsa 20 dk sonra kendiliğinden kalkar (liste zaten
/// kendiliğinden açılıyor; hemen açılmayan dosyanın daha uzun süre işarete ihtiyacı yok).
enum NewMark {
    static let lifetime: TimeInterval = 20 * 60

    static func isFresh(since date: Date) -> Bool {
        Date.now.timeIntervalSince(date) < lifetime
    }

    /// En yakın sürenin dolduğu an geldiğinde `onExpire` çağrılır (görünüm noktayı kaldırsın diye).
    final class Timer {
        private var task: Task<Void, Never>?

        func schedule(earliest dates: some Sequence<Date>, onExpire: @escaping @MainActor () -> Void) {
            task?.cancel()
            guard let next = dates.map({ $0.addingTimeInterval(lifetime) }).filter({ $0 > .now }).min() else { return }
            task = Task {
                try? await Task.sleep(for: .seconds(next.timeIntervalSinceNow + 0.5))
                guard !Task.isCancelled else { return }
                onExpire()
            }
        }
    }
}
