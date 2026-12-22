//
//  SettingsView.swift
//  NotchPoint
//

import SwiftUI

/// Ayarlar penceresinde açık olan sekme; çentikteki yönlendirmeler (ör. "Ajanları bağla") doğrudan ilgili sekmeyi açar.
@Observable
final class SettingsRouter {
    static let shared = SettingsRouter()

    enum Page: CaseIterable {
        case general, files, clipboard, ai, music

        /// Çentikteki karşılığı; Genel'in yok.
        private var tab: NotchTab? {
            switch self {
            case .general: nil
            case .files: .files
            case .clipboard: .clipboard
            case .ai: .ai
            case .music: .music
            }
        }

        var title: String { tab?.title ?? loc("Genel") }
        var symbol: String { tab?.symbol ?? "gearshape.fill" }
        var tint: Color { tab?.tint ?? Color(white: 0.45) }
    }

    var page: Page = .general

    private init() {}
}

/// Ayarlar penceresi: solda sayfalar (Genel ve çentikteki her sekme), sağda seçili sayfa.
/// Her sayfada önce Görünüm, sonra o sekmenin kendi işleri gelir.
struct SettingsView: View {
    private let router = SettingsRouter.shared

    var body: some View {
        // Liste hep açık: gizlenirse geri getirecek düğme yok.
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(selection: Binding<SettingsRouter.Page?>(
                get: { router.page },
                // Boş yere basınca seçim kalkmasın.
                set: { if let page = $0 { router.page = page } }
            )) {
                ForEach(SettingsRouter.Page.allCases, id: \.self) { page in
                    Label {
                        Text(page.title)
                    } icon: {
                        SettingsIcon(page: page)
                    }
                    .padding(.vertical, 2)
                }
            }
            .toolbar(removing: .sidebarToggle)
            .navigationSplitViewColumnWidth(min: 180, ideal: 180, max: 180)
        } detail: {
            page
                .navigationTitle(router.page.title)
        }
        // En uzun sayfa (Genel) kaydırmadan sığsın.
        .frame(width: 780, height: 600)
    }

    @ViewBuilder
    private var page: some View {
        switch router.page {
        case .general: GeneralSettingsView()
        case .files: FilesSettingsView()
        case .clipboard: ClipboardSettingsView()
        case .ai: AISettingsView()
        case .music: MusicSettingsView()
        }
    }
}

extension OpenSettingsAction {
    /// Ayarlar'ı açar ve her durumda öne getirir.
    /// Ajan uygulama olduğumuz ve tıklama etkin olmayan panelden geldiği için pencere zaten
    /// açıksa `openSettings()` onu öne getirmiyordu; arkada kalıyor, açılmamış gibi görünüyordu.
    /// `page` verilirse Ayarlar o sekmede açılır.
    func openInFront(_ page: SettingsRouter.Page? = nil) {
        if let page { SettingsRouter.shared.page = page }
        NSApp.activate()
        self()
        // Yeni açılan pencere bir sonraki turda oluşur; ondan sonra öne alınır.
        Task { @MainActor in
            // SwiftUI'nin Ayarlar penceresi kimliği: "com_apple_SwiftUI_Settings_window".
            guard let window = NSApp.windows.first(where: {
                $0.identifier?.rawValue.contains("Settings_window") == true
            }) else { return }
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            // Açılınca klavye odağı ilk öğeye düşüp mavi vurgu bırakıyordu; odak kimsede kalmasın.
            window.makeFirstResponder(nil)
        }
    }
}
