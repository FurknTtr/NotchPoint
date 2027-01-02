//
//  PasteTextView.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Düz metin kutusu; görsel de yapıştırılabilir (SwiftUI'nin `TextEditor`'ü görseli yok sayıyor). İmleç kutuda hazır
/// gelir; pencere klavyeyi yeniden alınca da kutuya döner.
struct PasteTextView: NSViewRepresentable {
    @Binding var text: String
    /// Yapıştırılan metin kutuya girdikten hemen sonra.
    let onPasteText: () -> Void
    let onPasteImage: (Data) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = ImagePastingTextView()
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.font = .systemFont(ofSize: 12)
        textView.textColor = .white.withAlphaComponent(0.9)
        textView.insertionPointColor = .white
        textView.drawsBackground = false
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.string = text
        textView.delegate = context.coordinator
        textView.setAccessibilityLabel(loc("Yaz ya da yapıştır"))
        textView.onPasteText = { [weak coordinator = context.coordinator] in coordinator?.parent.onPasteText() }
        textView.onPasteImage = { [weak coordinator = context.coordinator] in coordinator?.parent.onPasteImage($0) }

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView, textView.string != text else { return }
        textView.string = text
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PasteTextView

        init(_ parent: PasteTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
        }
    }
}

final class ImagePastingTextView: NSTextView {
    var onPasteText: (() -> Void)?
    var onPasteImage: ((Data) -> Void)?
    private var keyObserver: (any NSObjectProtocol)?

    /// Pano yalnızca burada, kişi yapıştırınca okunur. İkisi birden varsa (ör. web'den seçim) metin.
    override func paste(_ sender: Any?) {
        paste(from: .general)
    }

    func paste(from pasteboard: NSPasteboard) {
        if let text = pasteboard.string(forType: .string), !text.isEmpty {
            insertText(text, replacementRange: selectedRange())
            onPasteText?()
        } else if let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) {
            onPasteImage?(data)
        }
    }

    /// Panoda yalnızca görsel varken de "Yapıştır" açık kalsın; yoksa ⌘V hiç gelmiyor.
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        item.action == #selector(paste(_:)) ? isEditable : super.validateUserInterfaceItem(item)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
        keyObserver = nil
        guard let window else { return }
        keyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.takeFocus() }
        }
        // Görünüm pencereye yerleşmeden odak alınamıyor.
        DispatchQueue.main.async { [weak self] in self?.takeFocus() }
    }

    private func takeFocus() {
        window?.makeFirstResponder(self)
    }
}
