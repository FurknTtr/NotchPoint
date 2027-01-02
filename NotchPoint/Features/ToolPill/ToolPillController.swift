//
//  ToolPillController.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Araç hapının penceresi: ⌘'ye tek başına basınca farenin olduğu ekranda açılır, yalnızca yine ⌘ ile kapanır. Dışarı
/// tıklayınca açık kalır, klavye tıklanan uygulamaya geçer; Esc açık araçtan seçeneklere döndürür.
///
/// Pencere yalnızca hap açıkken vardır. Çentik paneli gibi sabit durur ve hapın inebileceği en alt yere kadar uzanır;
/// içinde sadece şekil oynar. Görünen hapın dışındaki tıklamalar alttaki uygulamaya geçer.
final class ToolPillController {
    /// Hap kapandıktan (penceresi kalktıktan) sonra.
    var onClose: (() -> Void)?
    /// Haptan dosya sürüklenirken imleç oynadıkça.
    var onDragMove: (() -> Void)?

    private let notch: NotchViewModel
    private let commandTap = CommandTap()
    /// NotchPoint'in durduğu ekran.
    private var notchGeometry: NotchGeometry?
    /// Açık hapın ekranı; fare başka ekrana geçse de değişmez.
    private var geometry: NotchGeometry?
    private var panel: NotchPanel?
    private var model: ToolPillModel?
    private var escapeMonitor: Any?
    /// Hap açılmadan önce klavye bizim bir penceremizdeyse (Ayarlar, çentik paneli) ona geri verilir.
    private weak var previousKeyWindow: NSWindow?

    /// Kenarda bırakılan yer: basınca çıkan ipucu ve yaylanma kesilmesin.
    private static let margin: CGFloat = 40

    init(notch: NotchViewModel) {
        self.notch = notch
    }

    func start() {
        commandTap.onTap = { [weak self] in self?.toggle() }
        commandTap.start()
    }

    /// Haptan dosya sürükleniyor.
    var isDraggingFile: Bool { model?.files.dragged != nil }

    var hasKeyboard: Bool { panel?.isKeyWindow == true }

    func owns(_ window: NSWindow) -> Bool { window === panel }

    /// Klavye haptan başka yere geçti: kapanınca eski penceremize dönmesin, o an önde olan uygulamada kalsın.
    func keyboardDidLeave() { previousKeyWindow = nil }

    /// Ekranlar değişince de çağrılır; hapın ekranı çıkarıldıysa hap çentiğin altına geçer.
    func place(on notchGeometry: NotchGeometry) {
        self.notchGeometry = notchGeometry
        guard let geometry, let model else { return }
        place(model, on: NSScreen.screens.first { $0.displayID == geometry.screen.displayID } ?? notchGeometry.screen)
    }

    private func place(_ model: ToolPillModel, on screen: NSScreen) {
        let geometry = NotchGeometry(screen: screen)
        self.geometry = geometry
        let isNotchScreen = screen.displayID == notchGeometry?.screen.displayID
        // Tam ekranda menü çubuğu yer kaplamaz, fark sıfırdır.
        model.menuBarHeight = isNotchScreen ? nil : screen.frame.maxY - screen.visibleFrame.maxY
        panel?.setFrame(geometry.topCenteredRect(size: Self.windowSize), display: true)
    }

    private static let windowSize = CGSize(
        width: ToolPillModel.maxSize.width + margin * 2,
        height: NotchViewModel.windowSize.height + ToolPillModel.gap + ToolPillModel.maxSize.height + margin
    )

    // MARK: - Açma / kapama

    private func toggle() {
        if model?.isShown == true { close() } else { open() }
    }

    private func open() {
        guard let notchGeometry else { return }
        // Kapanma animasyonu sürüyorsa beklemeden kaldır.
        removePanel()
        previousKeyWindow = NSApp.windows.first(where: \.isKeyWindow)

        let model = ToolPillModel()
        let panel = NotchPanel(contentRect: .zero)
        let hostingView = NSHostingView(rootView: ToolPillView(model: model, notch: notch).localizedRoot())
        hostingView.sizingOptions = []
        // SwiftUI görünümü doğrudan pencerenin içeriği olunca pencereyi kendi animasyonuna göre boyutlandırmaya kalkıyor;
        // hap açılırken bu sonsuz döngüye girip uygulamayı çökertiyordu (macOS 27.0.1). Arada düz bir görünüm durur.
        let container = NSView()
        hostingView.autoresizingMask = [.width, .height]
        container.addSubview(hostingView)
        panel.contentView = container
        panel.ignoresMouseEvents = true
        model.files.onDragMove = { [weak self] in self?.letDragThrough(at: $0) }
        self.model = model
        self.panel = panel
        let mouse = NSEvent.mouseLocation
        place(model, on: NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? notchGeometry.screen)
        installEscape()

        // Uygulamayı öne almadan klavyeyi alır (Spotlight gibi): Esc ve yazı hapa gelsin.
        panel.orderFrontRegardless()
        panel.makeKey()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) { model.isShown = true }
        handleMouseMovement()
    }

    private func close() {
        guard let model, model.isShown else { return }
        panel?.ignoresMouseEvents = true
        withAnimation(.easeOut(duration: 0.12)) {
            model.isShown = false
        } completion: { [weak self] in
            // Bu arada yeniden açıldıysa yeni hapa dokunma.
            guard let self, self.model === model else { return }
            removePanel()
            onClose?()
        }
    }

    private func removePanel() {
        guard let panel else { return }
        let hadKeyboard = panel.isKeyWindow
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        model?.translation.stop()
        panel.orderOut(nil)
        panel.contentView = nil
        self.panel = nil
        model = nil
        geometry = nil
        // Kapalı çentik klavyeyi tutmaz.
        if hadKeyboard, let previousKeyWindow, previousKeyWindow.isVisible,
           !(previousKeyWindow is NotchPanel) || notch.isOpen {
            previousKeyWindow.makeKey()
        }
        previousKeyWindow = nil
    }

    /// Yazı kutusu Esc'yi kendisi kullanıp kelime önerisi açıyor; hap ondan önce görür.
    private func installEscape() {
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            let handled = MainActor.assumeIsolated { self?.handleEscape() ?? false }
            return handled ? nil : event
        }
    }

    /// Açık araçtan seçeneklere döner; seçeneklerdeyken bir şey yapmaz. Klavye hapta değilse tuşa karışmaz.
    private func handleEscape() -> Bool {
        guard let panel, let model, panel.isKeyWindow,
              // Japonca gibi girişte harf seçimi sürüyorsa Esc onu bitirir.
              (panel.firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
        if model.tool != nil { model.showOptions() }
        return true
    }

    // MARK: - Fare

    /// İmleç hapın üstünde mi; `gap`: hapın üst kenarının bu kadar yukarısı da sayılır.
    private func containsMouse(at point: NSPoint = NSEvent.mouseLocation, gap: CGFloat = 0) -> Bool {
        guard let geometry, let model, model.isShown else { return false }
        var area = geometry.topCenteredRect(size: CGSize(width: model.size.width, height: model.top(under: notch) + model.size.height))
        area.size.height = model.size.height + gap
        return area.contains(point)
    }

    /// İmleç panelin altındaki hapta ya da aradaki boşlukta: panel kapanmasın. Hap başka ekrandaysa panelle ilgisi yok.
    var keepsPanelOpen: Bool { model?.menuBarHeight == nil && containsMouse(gap: ToolPillModel.gap) }

    /// Çentiğin fare izleyicilerinden her harekette çağrılır.
    func handleMouseMovement() {
        // Basılıyken değişmez: yazı seçerken imleç dışarı çıkabilir.
        guard let panel, model?.isShown == true, NSEvent.pressedMouseButtons == 0 else { return }
        let isOutside = !containsMouse()
        if panel.ignoresMouseEvents != isOutside { panel.ignoresMouseEvents = isOutside }
    }

    /// Hapın penceresi görünenden çok büyük. Haptan dosya sürüklenirken imleç hapın dışındaysa pencere aradan çekilir;
    /// yoksa dosya alttaki masaüstüne değil bu görünmez pencereye bırakılmış olur ve geri döner. Hapın üstünde
    /// bırakmak ise vazgeçmektir, altındakine düşmez.
    private func letDragThrough(at point: NSPoint) {
        panel?.ignoresMouseEvents = !containsMouse(at: point)
        onDragMove?()
    }
}

private extension NSScreen {
    /// Ekranlar değişince `NSScreen` nesneleri yenilenir; ekranın kendisi bununla tanınır.
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
