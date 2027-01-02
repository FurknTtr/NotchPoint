//
//  NotchWindowController.swift
//  NotchPoint
//

import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Çentik panelini oluşturur, ekrana yerleştirir ve hover ile açılıp kapanmasını yönetir.
///
/// Pencere her zaman en büyük panel boyutunda sabit durur; sekme değişince yeniden
/// boyutlandırılmaz (pencere kayınca içerik bir kare geç kalıp titriyordu), sadece içindeki
/// şekil animasyonla değişir. Tıklamalar yalnızca imleç görünen şeklin üzerindeyken alınır;
/// dışındaki şeffaf alanda `ignoresMouseEvents = true` olur ve tıklamalar alttaki uygulamaya
/// geçer. İmleç konumu global/yerel fare olay monitörleriyle izlenir (polling yok).
final class NotchWindowController {
    private let viewModel = NotchViewModel()
    private let filesBrowser = FilesBrowser()
    /// Panel kapalıyken en son olan olay; imleç gelince o sekmeden açılır.
    private let latestEvent = LatestEvent()
    private var panel: NotchPanel?
    /// ⌘ ile açılan araç hapı; panelden ayrı pencere.
    private lazy var toolPill = ToolPillController(notch: viewModel)
    private var geometry: NotchGeometry?

    private var eventMonitors: [Any] = []
    private var screenObserverTask: Task<Void, Never>?
    private var menuObserverTasks: [Task<Void, Never>] = []
    /// Bağlam menüsü veya "…" menüsü açıkken panel kapanmamalı.
    private var isMenuTracking = false
    private var openTask: Task<Void, Never>?
    private var closeTask: Task<Void, Never>?

    /// Sekme kısayolları, her yerden aç/kapat: ⌥ Space → AI, ⌃⌥F → Dosyalar, ⌃⌥V → Pano, ⌃⌥M → Müzik.
    /// (Sadece ⌃ + harf metin düzenleme kısayollarıyla çakışıyor; ⌃⌥ + harf sistemde boş.)
    private var hotKeys: [GlobalHotKey] = []
    /// Fareye başka bir uygulamada basıldığı andaki sürükleme panosu sayacı; bizim panelde basıldıysa `nil`.
    private var dragCountAtOutsidePress: Int?

    /// Klavyeyle açıldıysa imleç dışarıdayken kapanmaz; imleç panele girince normale döner.
    private var isOpenedByKeyboard = false
    private static let keyboardHoldReason = "keyboard-open"
    private var resignKeyTask: Task<Void, Never>?

    private let openDelay: Duration = .milliseconds(150)
    private let closeDelay: Duration = .milliseconds(300)
    private let dragRecheckInterval: Duration = .milliseconds(200)

    func start() {
        let panel = NotchPanel(contentRect: .zero)
        let rootView = NotchRootView(viewModel: viewModel) { [weak self] in
            self?.handleMouseMovement()
        }
        .environment(filesBrowser)
        .localizedRoot()
        let hostingView = NSHostingView(rootView: rootView)
        // Pencere boyutunu SwiftUI değil, biz belirliyoruz.
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        panel.ignoresMouseEvents = true
        self.panel = panel

        layoutPanel()
        panel.orderFrontRegardless()

        installEventMonitors()
        observeScreenChanges()
        observeMenuTracking()
        installKeyboardAccess()
        installToolPill()
        PanelHold.onCloseNow = { [weak self] in self?.close() }

        AgentInbox.shared.onAttention = { [weak self] in self?.handleAgentAttention($0) }
        AgentInbox.shared.start()
        watchLatestEvents()
    }

    /// Olaylar sadece panel kapalıyken sayılır: açıkken zaten oradasın. Kopyalama Ayarlar öndeyken de sayılmaz.
    private func watchLatestEvents() {
        ClipboardMonitor.shared.onCopy = { [weak self] in
            guard let self, !NSApp.isActive, !self.viewModel.isOpen else { return }
            self.latestEvent.recordCopy(needed: AppSettings.shared.clipboardOpenCopies)
        }
        viewModel.onClipboardSeen = { [weak self] in self?.latestEvent.clipboardSeen() }
        latestEvent.onPendingTabChange = { [weak self] in self?.viewModel.upcomingTab = $0 }
        filesBrowser.recents.onNewDownload = { [weak self] in self?.recordWhileClosed(.download) }
        filesBrowser.captures.onNewCapture = { [weak self] in self?.recordWhileClosed(.screenCapture) }
        NowPlaying.shared.onUserChange = { [weak self] in self?.recordWhileClosed(.music) }
        // AI bildirimi `handleAgentAttention`'dan gelir.
    }

    /// Kapalı sekmeye ait ayar kapalıysa olay hiç olmamış sayılır (önceki olay geçerli kalır).
    private func recordWhileClosed(_ event: LatestEvent.Kind) {
        guard !viewModel.isOpen, Self.isEnabled(event) else { return }
        latestEvent.record(event)
    }

    private static func isEnabled(_ event: LatestEvent.Kind) -> Bool {
        let settings = AppSettings.shared
        switch event {
        case .download, .screenCapture: return settings.filesOpensOnEvents
        case .agent: return settings.aiOpensOnNotice
        case .music: return settings.musicOpensOnMediaKeys
        case .copy: return settings.clipboardOpenCopies > 0  // Sayım `LatestEvent.recordCopy`'de.
        }
    }

    // MARK: - Klavye ile açma (sekme kısayolları)

    private func installKeyboardAccess() {
        let shortcuts: [(keyCode: Int, modifiers: Int, tab: NotchTab)] = [
            (kVK_Space, optionKey, .ai),
            (kVK_ANSI_F, controlKey | optionKey, .files),
            (kVK_ANSI_V, controlKey | optionKey, .clipboard),
            (kVK_ANSI_M, controlKey | optionKey, .music),
        ]
        hotKeys = shortcuts.compactMap { shortcut in
            GlobalHotKey(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
                self?.toggleFromKeyboard(tab: shortcut.tab)
            }
        }

        // Esc: sekmenin içindeyse sekme çubuğuna çık, çubuktaysa paneli kapat.
        panel?.onCancel = { [weak self] in
            if NotchKeyboard.shared.isTabBarFocused {
                self?.close()
            } else {
                NotchKeyboard.shared.focusTabBar()
            }
        }

        // Sekme çubuğu odaktayken oklar / ⏎ / Esc burada işlenir, sekmenin içine gitmez.
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            let keyCode = Int(event.keyCode)
            let handled = MainActor.assumeIsolated { self?.handleTabBarKey(keyCode) ?? false }
            return handled ? nil : event
        }) {
            eventMonitors.append(monitor)
        }

        // Klavyeyle açıkken başka bir yere tıklanırsa (panel klavyeyi kaybederse) kapan.
        resignKeyTask = Task { [weak self] in
            for await notification in NotificationCenter.default.notifications(named: NSWindow.didResignKeyNotification) {
                guard let self, let window = notification.object as? NSWindow else { continue }
                if self.toolPill.owns(window) { self.toolPill.keyboardDidLeave() }
                guard self.isOpenedByKeyboard,
                      // Araç hapı panelin altında açılır: klavye ikisi arasında gidip gelirken panel kalır.
                      window === self.panel || self.toolPill.owns(window),
                      self.panel?.isKeyWindow != true, !self.toolPill.hasKeyboard,
                      // Klavyeyi alan kendi açtığımız bir şeyse (ör. Quick Look) panel kalır.
                      !PanelHold.isActive(besides: Self.keyboardHoldReason) else { continue }
                self.close()
            }
        }
    }

    private func installToolPill() {
        toolPill.onClose = { [weak self] in
            // Hap kapanınca AppKit klavyeyi kapalı çentiğe verebiliyor; öndeki uygulamaya dönsün.
            self?.resignKeyIfNeeded()
            self?.handleMouseMovement()
        }
        // Açık panelin de şeffaf kenarı büyük; haptan sürüklenen dosya ona takılmasın.
        toolPill.onDragMove = { [weak self] in
            guard let self else { return }
            updateClickThrough(isMouseInside: isMouseInsideActiveArea)
        }
        toolPill.start()
    }

    /// Kısayola basılınca: panel o sekmede açıksa kapat; başka sekmede açıksa o sekmeye geç;
    /// kapalıysa o sekmeyle aç. Sekme çubuğunda başlar: ← → gez, ↓ içeri in.
    private func toggleFromKeyboard(tab: NotchTab) {
        if viewModel.isOpen, viewModel.selectedTab == tab {
            close()
            return
        }

        if viewModel.isOpen {
            // Açık panelde sekme geçişi, sekme çubuğuna tıklamakla aynı yay.
            withAnimation(NotchViewModel.tabAnimation) { viewModel.selectedTab = tab }
        } else {
            viewModel.selectedTab = tab
        }
        isOpenedByKeyboard = true
        PanelHold.hold(Self.keyboardHoldReason)
        cancelOpen()
        cancelClose()
        open(showingLatestEvent: false)
        // Uygulamayı öne almadan panel klavyeyi alır (Spotlight gibi).
        panel?.makeKey()
        NotchKeyboard.shared.focusTabBar()
    }

    /// Sekme çubuğu odaktayken: ← → sekme, ↓ / ⏎ içeri, Esc kapat. `true`: tuş burada işlendi.
    private func handleTabBarKey(_ keyCode: Int) -> Bool {
        guard viewModel.isOpen, panel?.isKeyWindow == true, NotchKeyboard.shared.isTabBarFocused else { return false }
        let tabs = NotchTab.allCases
        let index = tabs.firstIndex(of: viewModel.selectedTab) ?? 0

        switch keyCode {
        case kVK_LeftArrow, kVK_RightArrow:
            let next = index + (keyCode == kVK_LeftArrow ? -1 : 1)
            guard tabs.indices.contains(next) else { return true }
            withAnimation(NotchViewModel.tabAnimation) { viewModel.selectedTab = tabs[next] }
        case kVK_DownArrow, kVK_Return:
            NotchKeyboard.shared.focusContent()
        case kVK_UpArrow:
            break
        case kVK_Escape:
            close()
        default:
            // Başka bir tuş (ör. Dosyalar'da harf yazıp aramaya başlamak) çubuktan çıkarır ve
            // sekmeye gider; yoksa ← → yazı kutusunda imleç yerine sekme değiştirirdi.
            NotchKeyboard.shared.reset()
            return false
        }
        return true
    }

    /// İmleç panele girdiyse artık normal (fareyle) davranış geçerli.
    private func endKeyboardMode() {
        guard isOpenedByKeyboard else { return }
        isOpenedByKeyboard = false
        PanelHold.release(Self.keyboardHoldReason)
    }

    // MARK: - Yerleşim

    private func layoutPanel() {
        guard let panel, let screen = NotchGeometry.preferredScreen() else { return }
        let geometry = NotchGeometry(screen: screen)
        self.geometry = geometry

        viewModel.hasNotch = geometry.hasNotch
        viewModel.closedSize = geometry.closedSize

        panel.setFrame(geometry.topCenteredRect(size: NotchViewModel.windowSize), display: true)
        toolPill.place(on: geometry)
    }

    private func observeScreenChanges() {
        screenObserverTask = Task { [weak self] in
            let changes = NotificationCenter.default.notifications(
                named: NSApplication.didChangeScreenParametersNotification
            )
            for await _ in changes {
                self?.layoutPanel()
            }
        }
    }

    private func observeMenuTracking() {
        let pairs: [(Notification.Name, Bool)] = [
            (NSMenu.didBeginTrackingNotification, true),
            (NSMenu.didEndTrackingNotification, false),
        ]
        menuObserverTasks = pairs.map { name, isTracking in
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: name) {
                    self?.isMenuTracking = isTracking
                }
            }
        }
    }

    // MARK: - Fare izleme

    private func installEventMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]

        // Diğer uygulamalara giden olaylar (panel kapalıyken imleç çentiğe gelince).
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let isPress = event.type == .leftMouseDown
            MainActor.assumeIsolated {
                if isPress { self?.dragCountAtOutsidePress = NSPasteboard(name: .drag).changeCount }
                self?.handleMouseMovement()
            }
        }) {
            eventMonitors.append(global)
        }

        // Kendi panelimize gelen olaylar (panel açıkken).
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let isPress = event.type == .leftMouseDown
            MainActor.assumeIsolated {
                if isPress { self?.dragCountAtOutsidePress = nil }
                self?.handleMouseMovement()
            }
            return event
        }) {
            eventMonitors.append(local)
        }
    }

    /// SwiftUI hover değişimlerinden de çağrılır; monitörlerin kaçırdığı durumlar için ek güvence.
    func handleMouseMovement() {
        guard geometry != nil else { return }
        toolPill.handleMouseMovement()

        let isInside = isMouseInsideActiveArea
        updateClickThrough(isMouseInside: isInside)

        if isInside, viewModel.isOpen {
            endKeyboardMode()
        }

        if isInside {
            cancelClose()
            if viewModel.isOpen { showFilesForOutsideDrag() } else { scheduleOpen() }
        } else {
            cancelOpen()
            if viewModel.isOpen {
                // İmleç panelden altındaki hapa geçince panel açık kalır.
                if toolPill.keepsPanelOpen { cancelClose() } else { scheduleClose() }
            }
        }
    }

    /// Başka bir uygulamadan dosya sürükleniyor mu? Basıldığından beri sürükleme panosuna dosya yazılmış olmalı:
    /// eski sürüklemeden kalan dosya, yazı seçme veya pencere taşıma sayılmaz.
    private var isDraggingFileFromOutside: Bool {
        guard let dragCountAtOutsidePress, (NSEvent.pressedMouseButtons & 1) != 0 else { return false }
        let pasteboard = NSPasteboard(name: .drag)
        return pasteboard.changeCount != dragCountAtOutsidePress && pasteboard.types?.contains(.fileURL) == true
    }

    /// Dosya bırakılabilen tek sekme Dosyalar: en son hangisi açık kalmış olursa olsun o gelir,
    /// liste kapanır ve ekranda sadece desk'ler kalır.
    private func showFilesForOutsideDrag() {
        guard isDraggingFileFromOutside, viewModel.selectedTab != .files || filesBrowser.source != nil else { return }
        withAnimation(viewModel.isOpen ? NotchViewModel.tabAnimation : nil) {
            viewModel.selectedTab = .files
            filesBrowser.showDesksOnly()
        }
    }

    /// Panel açılırken (imleçle): en son olay varsa onun sekmesi gelir.
    private func show(_ event: LatestEvent.Kind) {
        viewModel.selectedTab = event.tab
        switch event {
        case .download: filesBrowser.showDownloads()
        case .screenCapture: filesBrowser.showRecent()
        case .copy, .agent, .music: break
        }
    }

    /// Pencere en büyük panel boyutunda sabit olduğu için, görünen şeklin dışındaki şeffaf
    /// alana gelen tıklamaların alttaki uygulamaya geçmesi gerekir.
    /// Sürükleme sürerken değiştirilmez; yoksa desk'e geri bırakma çalışmazdı.
    private func updateClickThrough(isMouseInside: Bool) {
        guard let panel else { return }
        // Panel "açık tut" (PanelHold) ile açık kalsa bile şeffaf alan tıklamaları yutmamalı;
        // sadece sürükleme/menü sırasında kilitlenir.
        let shouldIgnore = !(viewModel.isOpen && (isMouseInside || (isInteractionInProgress && !toolPill.isDraggingFile)))
        if panel.ignoresMouseEvents != shouldIgnore {
            panel.ignoresMouseEvents = shouldIgnore
        }
    }

    private var isMouseInsideActiveArea: Bool {
        guard let geometry else { return false }
        let mouse = NSEvent.mouseLocation

        if viewModel.isOpen {
            return geometry.topCenteredRect(size: viewModel.panelSize)
                .insetBy(dx: 0, dy: -1)
                .contains(mouse)
        } else {
            // Kapalı çentiği yakalamak kolay olsun diye biraz genişletilmiş alan.
            return geometry.topCenteredRect(size: viewModel.closedBodySize)
                .offsetBy(dx: viewModel.closedBodyOffset, dy: 0)
                .insetBy(dx: -8, dy: -1)
                .contains(mouse)
        }
    }

    /// Sürükleme veya menü sürüyor (sol fare tuşu basılı, sürükleme bildirildi ya da menü açık).
    private var isInteractionInProgress: Bool {
        viewModel.isDragging || isMenuTracking || (NSEvent.pressedMouseButtons & 1) != 0
    }

    /// Bir etkileşim sürüyorsa veya bir özellik paneli tutuyorsa (ör. çeviri sürüyor,
    /// klavyeyle açıldı) panel kapanmaz.
    private var shouldStayOpen: Bool {
        isInteractionInProgress || PanelHold.isActive
    }

    // MARK: - Açma / kapama

    private func scheduleOpen() {
        guard openTask == nil else { return }
        openTask = Task { [weak self, openDelay] in
            try? await Task.sleep(for: openDelay)
            guard let self, !Task.isCancelled else { return }
            self.openTask = nil
            if self.isMouseInsideActiveArea { self.open() }
        }
    }

    private func scheduleClose() {
        guard closeTask == nil else { return }
        closeTask = Task { [weak self, closeDelay, dragRecheckInterval] in
            try? await Task.sleep(for: closeDelay)
            while let self, !Task.isCancelled {
                if self.isMouseInsideActiveArea || self.toolPill.keepsPanelOpen {
                    self.closeTask = nil
                    return
                }
                if self.shouldStayOpen {
                    // Sürükleme / menü bitene kadar bekle, sonra tekrar değerlendir.
                    try? await Task.sleep(for: dragRecheckInterval)
                    continue
                }
                self.closeTask = nil
                self.close()
                return
            }
        }
    }

    private func cancelOpen() {
        openTask?.cancel()
        openTask = nil
    }

    private func cancelClose() {
        closeTask?.cancel()
        closeTask = nil
    }

    private func open(showingLatestEvent: Bool = true) {
        guard !viewModel.isOpen else { return }
        // Olay her açılışta görülmüş sayılır; sürükleme ve kısayol ondan önce gelir.
        let event = latestEvent.take()
        if isDraggingFileFromOutside {
            showFilesForOutsideDrag()
        } else if showingLatestEvent, viewModel.opensOnWaitingAgent {
            show(.agent)
        } else if showingLatestEvent, let event {
            show(event)
        }
        panel?.ignoresMouseEvents = false
        withAnimation(NotchViewModel.openAnimation) {
            viewModel.isOpen = true
        }
    }

    private func close() {
        guard viewModel.isOpen else { return }
        endKeyboardMode()
        NotchKeyboard.shared.reset()
        cancelClose()
        panel?.ignoresMouseEvents = true
        withAnimation(NotchViewModel.closeAnimation) {
            viewModel.isOpen = false
        } completion: { [weak self] in
            AgentLinks.shared.panelDidClose()
            self?.resignKeyIfNeeded()
        }
    }

    // MARK: - Ajanlar

    /// Ajan bildiriminde panel açılmaz (kullanıcı istedi); sadece çentik ajanın renginde yanıp söner.
    private func handleAgentAttention(_ attention: AgentAttention) {
        switch attention {
        case .notice(let agent):
            viewModel.flashGlow(agent)
            recordWhileClosed(.agent)
        case .preview(let agent):
            viewModel.previewGlow(agent)
        }
    }

    /// Panel tıklamayla key olduysa, kapanınca klavyeyi öndeki uygulamaya geri ver.
    /// Panel kısa süre gizlenip tekrar gösterilir; kapalı çentik siyah olduğu için fark edilmez.
    private func resignKeyIfNeeded() {
        guard let panel, panel.isKeyWindow, !viewModel.isOpen else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }
}
