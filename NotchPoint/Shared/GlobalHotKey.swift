//
//  GlobalHotKey.swift
//  NotchPoint
//

import Carbon.HIToolbox

/// Sistem genelinde çalışan klavye kısayolu (hangi uygulama öndeyse olsun).
/// macOS'un kısayol kayıt sistemini kullanır; Erişilebilirlik izni gerekmez.
/// Kısayol kayıtlıyken o tuş bileşimi diğer uygulamalara gitmez.
final class GlobalHotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void
    /// Her kısayolun kendi kimliği. Bütün kısayol olayları her işleyiciye uğradığı için işleyici
    /// sadece kendi kimliğindeki olayı alır; yoksa bir kısayol hepsini tetiklerdi.
    private let id: UInt32
    private static var nextID: UInt32 = 1
    private static let signature = OSType(0x4E50_4E54) // "NPNT"

    /// - Parameters:
    ///   - keyCode: Sanal tuş kodu (ör. `kVK_Space`).
    ///   - modifiers: Carbon değiştirici maskesi (ör. `optionKey`).
    init?(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        self.action = action
        id = Self.nextID
        Self.nextID += 1

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()

        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                var pressedID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &pressedID
                )
                // Kısayol olayları ana iş parçacığında gelir.
                return MainActor.assumeIsolated {
                    let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
                    guard status == noErr, pressedID.signature == GlobalHotKey.signature, pressedID.id == hotKey.id else {
                        // Başka kısayolun olayı: sıradaki işleyiciye bırak.
                        return OSStatus(eventNotHandledErr)
                    }
                    hotKey.action()
                    return noErr
                }
            },
            1,
            &eventType,
            context,
            &handlerRef
        )
        guard handlerStatus == noErr else { return nil }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let registerStatus = RegisterEventHotKey(
            UInt32(keyCode),
            UInt32(modifiers),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        guard registerStatus == noErr else {
            if let handlerRef { RemoveEventHandler(handlerRef) }
            return nil
        }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
