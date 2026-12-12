//
//  ClipboardEditorWindows.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Pano kartlarının düzenleme pencereleri (sağ tık › Düzenle).
///
/// Panel yerine ayrı pencere: daha geniş alan, normal pencere olduğu için ⌘C/⌘V/⌘Z gibi
/// standart kısayollar çalışır ve panel imleç çıkınca rahatça kapanabilir.
/// Aynı kart tekrar düzenlenmek istenirse yeni pencere açılmaz, açık olan öne gelir.
final class ClipboardEditorWindows {
    static let shared = ClipboardEditorWindows()

    private var controllers: [UUID: EditorWindowController] = [:]

    private init() {}

    func open(_ item: ClipboardItem) {
        NSApp.activate()

        if let existing = controllers[item.id] {
            existing.window.makeKeyAndOrderFront(nil)
            return
        }

        let controller = EditorWindowController(item: item) { [weak self] in
            self?.controllers[item.id] = nil
            self?.returnFocusIfIdle()
        }
        controllers[item.id] = controller
        controller.window.makeKeyAndOrderFront(nil)
    }

    /// Son pencere de kapandıysa ve açık başka pencere (ör. Ayarlar) yoksa NotchPoint'i
    /// arka plana alır; böylece önceki uygulama tekrar öne gelir.
    private func returnFocusIfIdle() {
        let hasOtherWindows = NSApp.windows.contains { window in
            window.isVisible && !(window is NSPanel) && window.canBecomeMain
        }
        if !hasOtherWindows {
            NSApp.hide(nil)
        }
    }
}

/// Tek bir düzenleme penceresi ve kapanış davranışı.
private final class EditorWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let session: ClipboardEditSession
    private let onClosed: () -> Void
    /// Kaydettikten veya "Kaydetme" dedikten sonra soru sormadan kapat.
    private var closesWithoutAsking = false

    init(item: ClipboardItem, onClosed: @escaping () -> Void) {
        session = ClipboardEditSession(item: item)
        self.onClosed = onClosed
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 450),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        super.init()

        window.title = session.title
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 420, height: 300)
        window.delegate = self
        window.contentView = NSHostingView(rootView: ClipboardEditorView(
            session: session,
            onCancel: { [weak self] in self?.window.performClose(nil) },
            onSaved: { [weak self] in self?.closeWithoutAsking() }
        ).localizedRoot())
        window.center()
    }

    private func closeWithoutAsking() {
        closesWithoutAsking = true
        window.close()
    }

    // MARK: - NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !closesWithoutAsking, session.document.isDirty else { return true }

        let alert = NSAlert()
        alert.messageText = loc("Değişiklikleri kaydetmek istiyor musun?")
        alert.informativeText = loc("Kaydetmezsen yaptığın değişiklikler kaybolur.")
        alert.addButton(withTitle: loc("Kaydet ve Kopyala"))
        alert.addButton(withTitle: loc("Kaydetme"))
        alert.addButton(withTitle: loc("Vazgeç"))

        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            switch response {
            case .alertFirstButtonReturn:
                Task {
                    await self.session.save()
                    self.closeWithoutAsking()
                }
            case .alertSecondButtonReturn:
                self.closeWithoutAsking()
            default:
                break
            }
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        onClosed()
    }
}
