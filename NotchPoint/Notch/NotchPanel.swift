//
//  NotchPanel.swift
//  NotchPoint
//

import AppKit

/// Kenarlıksız, şeffaf ve odak çalmayan panel. Menü çubuğunun üstünde, tüm Space'lerde
/// ve tam ekran uygulamaların üzerinde görünür.
final class NotchPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isFloatingPanel = true
        hidesOnDeactivate = false
        // Düzenleme penceresi kapanınca uygulama gizlenir (önceki uygulama öne gelsin);
        // çentik paneli bundan etkilenmemeli.
        canHide = false
        becomesKeyOnlyIfNeeded = true
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false

        // Menü çubuğunun üstünde dursun.
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    // İleride metin girişi (AI sekmesi) ve Quick Look için klavye alabilmeli.
    // `.nonactivatingPanel` sayesinde key olsa bile uygulama aktifleşmez.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Esc'ye basılınca (odaktaki görünüm Esc'yi kendisi kullanmadıysa).
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    // Panele tıklanınca klavye girişini al (ör. boşluk ile Quick Look).
    // Uygulama aktifleşmediği için öndeki uygulama önde kalmaya devam eder.
    override func sendEvent(_ event: NSEvent) {
        if (event.type == .leftMouseDown || event.type == .rightMouseDown), !isKeyWindow {
            makeKey()
        }
        super.sendEvent(event)
    }
}
