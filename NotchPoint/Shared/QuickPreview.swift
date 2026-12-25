//
//  QuickPreview.swift
//  NotchPoint
//

import AppKit
import Quartz

/// Dosyalar'ın ve panonun Quick Look önizlemesi: açık dosya ve ← → ile gezilenler. Açıkken panel kapanmaz (önizlemeyi de götürürdü).
///
/// Quick Look açılırken klavyeyi panelden alıyor, ama uygulama önde olmadığı için tuşlar ona da gelmiyor, arkadaki
/// uygulamaya gidiyordu (ikinci boşluk kapatmıyordu). Bu yüzden klavye panelde tutulur, tuşları sekme işler.
@Observable
final class QuickPreview {
    static let holdReason = "quick-preview"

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
                guard QLPreviewPanel.sharedPreviewPanelExists(), let preview = QLPreviewPanel.shared(), preview.isVisible,
                      let panel = NSApp.windows.first(where: { $0 is NotchPanel }) else { continue }
                Self.raise(preview, above: panel)
                if !panel.isKeyWindow {
                    panel.makeKey()
                }
            }
        }
    }

    /// Çentik paneli menü çubuğunun üstünde durduğu için önizleme penceresinin üst kısmı panelin altında kalıyordu;
    /// önizleme panelin bir üst katına alınır.
    private static func raise(_ preview: QLPreviewPanel, above panel: NSWindow) {
        guard preview.level.rawValue <= panel.level.rawValue else { return }
        preview.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
    }
}
