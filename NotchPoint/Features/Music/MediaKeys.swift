//
//  MediaKeys.swift
//  NotchPoint
//

import AppKit

/// Klavyedeki medya tuşları (F7 / F8 / F9): sadece basıldığı an tutulur, tuşun kendisine dokunulmaz.
/// Hemen ardından gelen müzik bildirimi "şarkıyı sen değiştirdin" sayılır (çentik Müzik'ten açılsın diye).
///
/// İzin gerekmez: Erişilebilirlik ve Giriş İzleme izni olmayan bir programa da geliyor (2026-12-21'de ölçüldü).
/// Bazı klavyeler F7 / F9'da önceki/sonraki yerine geri/ileri sar kodu gönderiyor; ikisi de sayılır.
final class MediaKeys {
    static let shared = MediaKeys()

    /// Çal/duraklat, sonraki, önceki, ileri sar, geri sar (`NX_KEYTYPE_*`).
    nonisolated private static let musicKeys: Set<Int> = [16, 17, 18, 19, 20]
    private var monitors: [Any] = []
    private var lastPress: Date?

    private init() {}

    func start() {
        guard monitors.isEmpty else { return }
        // Panel klavyeyi almışken tuş bize gelir; diğer her durumda öndeki uygulamaya.
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined, handler: { event in
            let isMusicKey = Self.isMusicKeyPress(event)
            MainActor.assumeIsolated { if isMusicKey { MediaKeys.shared.lastPress = .now } }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .systemDefined, handler: { event in
            let isMusicKey = Self.isMusicKeyPress(event)
            MainActor.assumeIsolated { if isMusicKey { MediaKeys.shared.lastPress = .now } }
            return event
        }) {
            monitors.append(local)
        }
    }

    /// Son `seconds` saniyede bir medya tuşuna basıldı mı?
    func wasPressed(within seconds: TimeInterval) -> Bool {
        lastPress.map { Date.now.timeIntervalSince($0) <= seconds } ?? false
    }

    nonisolated private static func isMusicKeyPress(_ event: NSEvent) -> Bool {
        guard event.subtype.rawValue == 8 else { return false }
        let code = (event.data1 & 0xFFFF0000) >> 16
        let isDown = (event.data1 & 0xFF00) >> 8 == 0xA
        return isDown && musicKeys.contains(code)
    }
}
