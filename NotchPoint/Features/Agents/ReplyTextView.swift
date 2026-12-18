//
//  ReplyTextView.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Yanıt kutusunun yazı alanı: macOS'un çok satırlı yazı görünümü (`NSTextView`). SwiftUI'nin dikey
/// `TextField`'ı altta tek satırlık alan gibi davranıp Shift+Enter'ı da "gönder" sayıyordu. Burada ⏎ gönderir,
/// ⇧⏎ / ⌥⏎ alt satıra iner; yazı 1–5 satır arası büyür, fazlası kaydırılır.
struct ReplyTextView: NSViewRepresentable {
    @Binding var text: String
    /// Yazının yüksekliği (SwiftUI çerçevesi için; 1–5 satır).
    @Binding var height: CGFloat
    /// Açılır açılmaz imleci kutuya koy (kart açılınca odak çalmasın diye kapatılabilir).
    var focusOnAppear = true
    var onSubmit: () -> Void

    static let font = NSFont.systemFont(ofSize: 12)
    static let maxLines: CGFloat = 5

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = SubmitTextView()
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.font = Self.font
        textView.textColor = .white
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
        textView.onSubmit = { [weak coordinator = context.coordinator] in coordinator?.parent.onSubmit() }

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.documentView = textView

        let focus = focusOnAppear
        DispatchQueue.main.async {
            if focus { textView.window?.makeFirstResponder(textView) }
            context.coordinator.updateHeight(textView)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? SubmitTextView else { return }
        if textView.string != text {
            textView.string = text
            context.coordinator.updateHeight(textView)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ReplyTextView

        init(_ parent: ReplyTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
            updateHeight(textView)
        }

        func updateHeight(_ textView: NSTextView) {
            guard let layoutManager = textView.layoutManager, let container = textView.textContainer else { return }
            layoutManager.ensureLayout(for: container)
            let line = layoutManager.defaultLineHeight(for: ReplyTextView.font)
            let used = layoutManager.usedRect(for: container).height
            let height = min(max(used, line), line * ReplyTextView.maxLines)
            if abs(parent.height - height) > 0.5 { parent.height = height }
        }
    }
}

/// ⏎ gönderir; ⇧⏎ ve ⌥⏎ alt satır. Türkçe/Çince gibi girişte harf seçimi sürerken (işaretli yazı) ⏎ seçimi bitirir.
final class SubmitTextView: NSTextView {
    var onSubmit: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        guard isReturn, !hasMarkedText() else {
            super.keyDown(with: event)
            return
        }
        if event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.option) {
            insertNewline(nil)
        } else {
            onSubmit?()
        }
    }
}
