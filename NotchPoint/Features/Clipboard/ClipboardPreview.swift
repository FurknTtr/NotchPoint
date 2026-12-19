//
//  ClipboardPreview.swift
//  NotchPoint
//

import AppKit
import Quartz

/// Panonun Quick Look önizlemesi: açık dosya ve ← → ile gezilenler. Açıkken panel kapanmaz (önizlemeyi de götürürdü).
///
/// Quick Look açılırken klavyeyi panelden alıyor, ama uygulama önde olmadığı için tuşlar ona da gelmiyor, arkadaki
/// uygulamaya gidiyordu (ikinci boşluk kapatmıyordu). Bu yüzden klavye panelde tutulur, tuşları `ClipboardTab` işler.
@Observable
final class ClipboardPreview {
    static let holdReason = "clipboard-preview"

    var url: URL? {
        didSet {
            guard (url == nil) != (oldValue == nil) else { return }
            if url == nil {
                PanelHold.release(Self.holdReason)
                keyboardTask?.cancel()
            } else {
                PanelHold.hold(Self.holdReason)
                keepKeyboardInPanel()
            }
        }
    }
    private(set) var urls: [URL] = []
    @ObservationIgnored private var keyboardTask: Task<Void, Never>?

    var isOpen: Bool { url != nil }

    func open(_ url: URL?, in urls: [URL]) {
        self.urls = urls
        self.url = url
    }

    func close() {
        url = nil
    }

    /// Kenarlarda durur.
    func step(by offset: Int) {
        guard let url, let index = urls.firstIndex(of: url), urls.indices.contains(index + offset) else { return }
        self.url = urls[index + offset]
    }

    /// Sadece açılırken; sonra önizlemeye tıklanırsa klavye onda kalır.
    private func keepKeyboardInPanel() {
        keyboardTask?.cancel()
        keyboardTask = Task {
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled else { return }
                let isVisible = QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible
                if isVisible, let panel = NSApp.windows.first(where: { $0 is NotchPanel }), !panel.isKeyWindow {
                    panel.makeKey()
                }
            }
        }
    }
}
