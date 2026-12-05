//
//  SpotifyPaneKeyboard.swift
//  NotchPoint
//

import AppKit
import Carbon.HIToolbox

/// Büyüteçle açılan arama alanında klavye. Yazı kutusu ↑ ↓ ⏎ tuşlarını kendisi yuttuğu için
/// (SwiftUI'nin `onKeyPress`'ine hiç ulaşmıyordu) tuşlar uygulama seviyesinde, kutu odaktayken yakalanır.
///
/// - Yazarken: ↓ listeye iner · ↑ / Esc baloncuklara çıkar.
/// - Listede (`listIndex`): ↑ ↓ gez · ⏎ çal · boşluk çalma listesini açar (şarkıda bir şey yapmaz) ·
///   açık listede ← geri · en üstte ↑ / Esc yazıya döner · harf yazınca yazıya döner.
@Observable
final class SpotifyPaneKeyboard {
    static let shared = SpotifyPaneKeyboard()

    /// Klavyeyle seçili satır; `nil`: yazı kutusunda yazılıyor.
    private(set) var listIndex: Int?

    /// Yazı kutusu odakta mı (görünüm bildirir). Değilse tuşlara dokunulmaz.
    @ObservationIgnored var isFieldFocused = false
    /// Alandan klavyeyle çıkış (büyüteç baloncuğuna dönülür).
    @ObservationIgnored private var onExit: () -> Void = {}
    @ObservationIgnored private var monitor: Any?

    private let spotify = SpotifyFeatures.shared
    private let browser = SpotifyPlaylistBrowser.shared

    private init() {}

    func start(onExit: @escaping () -> Void) {
        self.onExit = onExit
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = Int(event.keyCode)
            let handled = MainActor.assumeIsolated { self?.handle(keyCode) ?? false }
            return handled ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        listIndex = nil
        isFieldFocused = false
    }

    /// İçerik değişince (yeni arama, liste açıldı/kapandı) seçim yazıya döner.
    func resetSelection() {
        listIndex = nil
    }

    // MARK: - Tuşlar

    /// `true`: tuş burada işlendi (yazı kutusuna gitmez).
    private func handle(_ keyCode: Int) -> Bool {
        guard isFieldFocused, NSApp.keyWindow is NotchPanel else { return false }

        guard let index = listIndex else {
            // Yazı kutusunda.
            switch keyCode {
            case kVK_DownArrow:
                if listCount > 0 { listIndex = 0 }
                return true
            case kVK_UpArrow, kVK_Escape:
                onExit()
                return true
            default:
                return false
            }
        }

        // Listede.
        switch keyCode {
        case kVK_DownArrow:
            listIndex = min(index + 1, max(listCount - 1, 0))
            // Açık listede son satıra gelince sonrakiler yüklensin (kaydırmayla aynı).
            if !spotify.isSearchActive, browser.openPlaylist != nil, listIndex == listCount - 1 {
                browser.loadMoreTracks()
            }
        case kVK_UpArrow:
            listIndex = index > 0 ? index - 1 : nil
        case kVK_Return, kVK_ANSI_KeypadEnter:
            activate(at: index, open: false)
        case kVK_Space:
            activate(at: index, open: true)
        case kVK_LeftArrow:
            // Açık listeden çalma listelerine dön.
            if !spotify.isSearchActive, browser.openPlaylist != nil {
                browser.close()
                listIndex = 0
            }
        case kVK_RightArrow:
            break
        case kVK_Escape:
            listIndex = nil
        default:
            // Başka bir tuş (harf vb.): yazıya dön, tuş kutuya gitsin.
            listIndex = nil
            return false
        }
        return true
    }

    /// O an gösterilen listedeki satır sayısı.
    private var listCount: Int {
        if spotify.isSearchActive { return spotify.searchResults.count }
        guard SpotifyAuth.shared.canReadPlaylists else { return 0 }
        return browser.openPlaylist != nil ? browser.tracks.count : browser.playlists.count
    }

    /// Şarkıda (arama sonucu / listedeki şarkı) ⏎ çalar, boşluk bir şey yapmaz. Çalma listesinde
    /// ⏎ listeyi baştan çalar, boşluk (`open`) içini açar.
    private func activate(at index: Int, open: Bool) {
        if spotify.isSearchActive {
            guard !open, spotify.searchResults.indices.contains(index) else { return }
            spotify.play(spotify.searchResults[index])
        } else if let playlist = browser.openPlaylist {
            guard !open, browser.tracks.indices.contains(index) else { return }
            browser.play(playlist, from: browser.tracks[index].uri)
        } else {
            guard browser.playlists.indices.contains(index) else { return }
            let playlist = browser.playlists[index]
            if open {
                browser.open(playlist)
                listIndex = 0
            } else {
                browser.play(playlist)
            }
        }
    }
}
