//
//  CommandTap.swift
//  NotchPoint
//

import AppKit

/// ⌘'ye tek başına basıp bırakma. ⌘C, ⌘Tab, ⌘+tık gibi kullanımlar ve uzun basış sayılmaz.
///
/// İzin istemez: ⌘'nin inip kalktığını `flagsChanged` izleyicileri görür; arada başka tuşa ya da fareye basılıp
/// basılmadığı sistemin sayaçlarından anlaşılır (hangi tuş olduğu okunmaz). Klavye bizim penceremizdeyken genel
/// izleyici olay görmediği için yerel izleyici de var.
final class CommandTap {
    /// Hapı açan tuşlar: sol ve sağ ⌘. Yalnızca sağa düşmek için 55'i çıkar.
    private static let keyCodes: Set<UInt16> = [55, 54]
    /// Bundan uzun basış, vazgeçilmiş bir kısayoldur.
    private static let longestTap: TimeInterval = 0.4

    var onTap: (() -> Void)?

    private struct Press {
        let keyCode: UInt16
        let time: TimeInterval
        let inputs: UInt32
    }

    private var press: Press?
    private var releaseCheck: Task<Void, Never>?
    private var monitors: [Any] = []

    func start() {
        guard monitors.isEmpty else { return }
        let global = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let keyCode = event.keyCode, flags = event.modifierFlags, time = event.timestamp
            MainActor.assumeIsolated { self?.flagsChanged(keyCode, flags, at: time) }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let keyCode = event.keyCode, flags = event.modifierFlags, time = event.timestamp
            MainActor.assumeIsolated { self?.flagsChanged(keyCode, flags, at: time) }
            return event
        }
        monitors = [global, local].compactMap(\.self)
    }

    /// `time`: olayın kendi zamanı; ana iş parçacığı o an meşgulse basış uzun görünmesin.
    func flagsChanged(_ keyCode: UInt16, _ flags: NSEvent.ModifierFlags, at time: TimeInterval) {
        let isCommandDown = flags.contains(.command)
        if let press, press.keyCode == keyCode, !isCommandDown {
            finish(press, at: time)
            return
        }
        // Basılıyken başka bir değiştirici tuş (öteki ⌘ dahil) oynadı.
        cancel()
        guard isCommandDown, Self.keyCodes.contains(keyCode),
              flags.isDisjoint(with: [.shift, .control, .option, .function]),
              NSEvent.pressedMouseButtons == 0 else { return }
        press = Press(keyCode: keyCode, time: time, inputs: Self.inputCount())
        watchRelease()
    }

    /// Bırakma olayı bazen gelmiyor (ölçüldü: 18 basışta bir). Sadece ⌘ basılıyken, en çok `longestTap` kadar bakılır.
    private func watchRelease() {
        releaseCheck = Task { [weak self] in
            while true {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !Task.isCancelled, let press else { return }
                let now = ProcessInfo.processInfo.systemUptime
                if !CGEventSource.flagsState(.hidSystemState).contains(.maskCommand) {
                    return finish(press, at: now)
                }
                if now - press.time > Self.longestTap { return cancel() }
            }
        }
    }

    private func finish(_ press: Press, at time: TimeInterval) {
        cancel()
        guard time - press.time <= Self.longestTap, Self.inputCount() == press.inputs else { return }
        onTap?()
    }

    private func cancel() {
        press = nil
        releaseCheck?.cancel()
        releaseCheck = nil
    }

    /// Bugüne kadarki tuş ve fare basışları; yalnızca değişip değişmediğine bakılır. ⌘Tab gibi sistemin yuttuğu tuşlar
    /// oturuma hiç ulaşmayabilir, başka uygulamanın ürettikleri de donanımda görünmez: ikisi birden toplanır.
    private static func inputCount() -> UInt32 {
        let states: [CGEventSourceStateID] = [.hidSystemState, .combinedSessionState]
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        return states.reduce(0) { total, state in
            types.reduce(total) { $0 &+ CGEventSource.counterForEventType(state, eventType: $1) }
        }
    }
}
