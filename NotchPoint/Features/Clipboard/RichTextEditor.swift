//
//  RichTextEditor.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Düzenleyicinin içeriği ve durumu. Metin görünümü SwiftUI'nin dışında yaşar;
/// kaydederken buradan okunur.
@Observable
final class EditorDocument {
    /// Yüklenen ilk içerik.
    var initialText = NSAttributedString()
    /// Plain = düz metin düzenleme (biçimlendirme yok).
    var isPlainText = false
    /// Kaydedilmemiş değişiklik var mı?
    var isDirty = false

    @ObservationIgnored weak var textView: NSTextView?

    /// Kaydedilecek metin: gri tonlu renkler temizlenmiş hâli (bkz. `TextColorNormalizer`).
    var currentText: NSAttributedString {
        TextColorNormalizer.normalized(textView?.attributedString() ?? initialText)
    }
}

/// Karanlık moddaki bir uygulamadan kopyalanan metin yazı rengini "beyaz" olarak taşır;
/// açık zeminde görünmez olur, başka yere yapıştırınca da beyaz gelir. Notlar'ın yaptığı gibi
/// gri tonlu (siyah/beyaz/gri) yazı ve arka plan renkleri atılır; metin tema rengini kullanır.
/// Bilerek verilmiş renkler (mavi link, kırmızı uyarı gibi) korunur.
enum TextColorNormalizer {
    static func normalized(_ text: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: text)
        let fullRange = NSRange(location: 0, length: result.length)

        for key in [NSAttributedString.Key.foregroundColor, .backgroundColor] {
            result.enumerateAttribute(key, in: fullRange) { value, range, _ in
                guard let color = value as? NSColor, isNeutral(color) else { return }
                result.removeAttribute(key, range: range)
            }
        }
        return result
    }

    /// Rengi olmayan yazı varsayılan olarak siyah çizilir (karanlık zeminde görünmez);
    /// ekranda tema rengini (`textColor`) alsın. Kaydederken `normalized` bunu tekrar temizler.
    static func forDisplay(_ text: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: text)
        let fullRange = NSRange(location: 0, length: result.length)
        result.enumerateAttribute(.foregroundColor, in: fullRange) { value, range, _ in
            if value == nil {
                result.addAttribute(.foregroundColor, value: NSColor.textColor, range: range)
            }
        }
        return result
    }

    /// Doygunluğu çok düşük renk (siyah, beyaz, gri). Sistem renkleri de o anki temada çözülür.
    private static func isNeutral(_ color: NSColor) -> Bool {
        guard let rgb = color.usingColorSpace(.sRGB) else { return true }
        let channels = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
        return (channels.max() ?? 0) - (channels.min() ?? 0) < 0.12
    }
}

/// AppKit metin editörü (NSTextView) sarmalayıcısı.
///
/// Görseller kilitli: bir görselin yerine dokunan her değişiklik (silme, üzerine yazma)
/// reddedilir; editöre görsel yapıştırılamaz/sürüklenemez. Görsellerin etrafındaki yazı
/// serbestçe düzenlenir, kalın/italik gibi biçimlendirmeler korunur.
struct RichTextEditor: NSViewRepresentable {
    let document: EditorDocument

    func makeCoordinator() -> Coordinator {
        Coordinator(document: document)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        textView.delegate = context.coordinator
        textView.isRichText = !document.isPlainText
        textView.importsGraphics = false
        textView.allowsImageEditing = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false

        // Notlar gibi: zemin ve yazı rengi sistem temasını izler (açıkta beyaz/siyah, karanlıkta koyu/açık).
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.insertionPointColor = .textColor
        textView.textContainerInset = NSSize(width: 18, height: 14)

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [
            .font: NSFont.systemFont(ofSize: 14),
            .foregroundColor: NSColor.textColor,
            .paragraphStyle: paragraph,
        ]

        textView.textStorage?.setAttributedString(
            TextColorNormalizer.forDisplay(TextColorNormalizer.normalized(document.initialText))
        )
        document.textView = textView
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {}

    final class Coordinator: NSObject, NSTextViewDelegate {
        private let document: EditorDocument

        init(document: EditorDocument) {
            self.document = document
        }

        func textDidChange(_ notification: Notification) {
            document.isDirty = true
        }

        /// Görsel kilidi: değişen aralıkta bir görsel (ek) varsa değişiklik yapılmaz.
        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
            guard let storage = textView.textStorage, affectedCharRange.length > 0 else { return true }
            var touchesAttachment = false
            storage.enumerateAttribute(.attachment, in: affectedCharRange) { value, _, stop in
                if value != nil {
                    touchesAttachment = true
                    stop.pointee = true
                }
            }
            if touchesAttachment {
                NSSound.beep()
                return false
            }
            return true
        }
    }
}
