//
//  Stopwatch.swift
//  NotchPoint
//

import SwiftUI

/// Haptaki kronometre. Hap kapanınca da sayar: geçen süre başlangıç anından hesaplanır, arkada çalışan bir şey yok.
@Observable
final class Stopwatch {
    static let shared = Stopwatch()

    /// Sürdüğü andan beri; duruyorsa `nil`.
    private(set) var startedAt: Date?
    /// Önceki turlardan biriken süre.
    private var accumulated: TimeInterval = 0
    /// Bir saati geçti: çentikte daha geniş yer ister.
    private(set) var hasHours = false
    @ObservationIgnored private var hourTask: Task<Void, Never>?

    var isRunning: Bool { startedAt != nil }
    var isZero: Bool { startedAt == nil && accumulated == 0 }

    func elapsed(at date: Date = .now) -> TimeInterval {
        accumulated + (startedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }

    func toggle() {
        if isRunning {
            accumulated = elapsed()
            startedAt = nil
            hourTask?.cancel()
        } else {
            startedAt = .now
            waitForHour()
        }
    }

    func reset() {
        startedAt = nil
        accumulated = 0
        hourTask?.cancel()
        hasHours = false
    }

    /// Saat dolana kadar tek bir bekleyiş; saniyede bir bakılmaz.
    private func waitForHour() {
        guard !hasHours else { return }
        let remaining = 3600 - accumulated
        hourTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled else { return }
            withAnimation(NotchViewModel.tabAnimation) { self?.hasHours = true }
        }
    }

    /// Saniyelerin tam değiştiği anlar buradan sayılır.
    var ticksFrom: Date { (startedAt ?? .now).addingTimeInterval(-accumulated) }
}

/// Kronometrenin süresi, "4:07" ya da "1:04:07". Sayarken saniyede bir yenilenir, dururken hiç.
struct StopwatchTime: View {
    private let stopwatch = Stopwatch.shared

    var body: some View {
        if stopwatch.isRunning {
            TimelineView(.periodic(from: stopwatch.ticksFrom, by: 1)) { context in
                text(at: context.date)
            }
        } else {
            text(at: .now)
        }
    }

    private func text(at date: Date) -> some View {
        // Küçük pay: tam saniyede uyanınca yuvarlama yüzünden bir önceki saniye görünmesin.
        Text(Self.format(stopwatch.elapsed(at: date) + 0.01))
            .monospacedDigit()
    }

    static func format(_ time: TimeInterval) -> String {
        let seconds = Int(time)
        let duration = Duration.seconds(seconds)
        return duration.formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
    }
}

struct StopwatchView: View {
    private let stopwatch = Stopwatch.shared

    var body: some View {
        HStack(spacing: 0) {
            StopwatchTime()
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(stopwatch.isRunning ? 1 : 0.7))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            PillButton(symbol: stopwatch.isRunning ? "pause.fill" : "play.fill", title: stopwatch.isRunning ? loc("Duraklat") : loc("Başlat"),
                       width: 22, height: 26, iconSize: 11) { stopwatch.toggle() }
            PillButton(symbol: "arrow.counterclockwise", title: loc("Sıfırla"), width: 22, height: 26, iconSize: 11) { stopwatch.reset() }
                .disabled(stopwatch.isZero)
                .opacity(stopwatch.isZero ? 0.4 : 1)
        }
    }
}
