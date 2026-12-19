//
//  SpotifyPaneKeyboard.swift
//  NotchPoint
//

import AppKit
import Carbon.HIToolbox

/// Büyüteçle açılan arama alanında klavye. Yazı kutusu ↑ ↓ ⏎ tuşlarını kendisi yuttuğu için
/// (SwiftUI'nin `onKeyPress`'ine hiç ulaşmıyordu) tuşlar uygulama seviyesinde, kutu odaktayken yakalanır.
///
/// - Yazarken: ↓ listeye iner · ↑ / Esc büyütece çıkar · ← → imleci oynatır, yazının başında ← / sonunda → alandan
///   çıkar (kutu boşken ikisi de).
/// - Listede (`listIndex`): ↑ ↓ gez · ⏎ şarkıyı çalar, çalma listesini açar · boşluk çalar (çalan şarkıda duraklat / devam) ·
///   açık listede ← geri, değilse ← ve → alandan çıkar · en üstte ↑ / Esc yazıya döner · harf yazınca yazıya döner.
@Observable
final class SpotifyPaneKeyboard {
    static let shared = SpotifyPaneKeyboard()

    /// Klavyeyle seçili satır; `nil`: yazı kutusunda yazılıyor.
    private(set) var listIndex: Int?

    /// Yazı kutusu odakta mı (görünüm bildirir). Değilse tuşlara dokunulmaz.
    var isFieldFocused = false
    /// Alandan klavyeyle çıkış ve yönü.
    @ObservationIgnored private var onExit: (MusicKeyNavigator.MoveDirection) -> Void = { _ in }
    @ObservationIgnored private var monitor: Any?

    private let spotify = SpotifyFeatures.shared
    private let browser = SpotifyPlaylistBrowser.shared

    private init() {}

    func start(onExit: @escaping (MusicKeyNavigator.MoveDirection) -> Void) {
        self.onExit = onExit
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = Int(event.keyCode)
            // ⇧ ⌥ ⌘ ile oklar yazıda seçim ve kelime atlama; onlara karışılmaz.
            let isPlain = event.modifierFlags.isDisjoint(with: [.shift, .option, .command, .control])
            let handled = MainActor.assumeIsolated { isPlain && self?.handle(keyCode) ?? false }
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
                exit(.up)
                return true
            case kVK_LeftArrow where isCursorAtEdge(.left):
                exit(.left)
                return true
            case kVK_RightArrow where isCursorAtEdge(.right):
                exit(.right)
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
            activate(at: index, with: .enter)
        case kVK_Space:
            activate(at: index, with: .space)
        case kVK_LeftArrow:
            // Açık listeden çalma listelerine dön.
            if !spotify.isSearchActive, browser.openPlaylist != nil {
                browser.close()
                listIndex = 0
            } else {
                exit(.left)
            }
        case kVK_RightArrow:
            exit(.right)
        case kVK_Escape:
            listIndex = nil
        default:
            // Başka bir tuş (harf vb.): yazıya dön, tuş kutuya gitsin.
            listIndex = nil
            return false
        }
        return true
    }

    private func exit(_ direction: MusicKeyNavigator.MoveDirection) {
        listIndex = nil
        onExit(direction)
    }

    /// İmleç yazının o ucunda mı (seçili yazı varken ok seçimi kaldırır, alandan çıkmaz).
    private func isCursorAtEdge(_ direction: MusicKeyNavigator.MoveDirection) -> Bool {
        guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return false }
        let cursor = editor.selectedRange()
        return cursor.length == 0 && cursor.location == (direction == .left ? 0 : (editor.string as NSString).length)
    }

    /// O an gösterilen listedeki satır sayısı.
    private var listCount: Int {
        if spotify.isSearchActive { return spotify.searchResults.count }
        guard SpotifyAuth.shared.canReadPlaylists else { return 0 }
        return browser.openPlaylist != nil ? browser.tracks.count : browser.playlists.count
    }

    private enum ActivationKey { case enter, space }

    /// Boşluk hep çalar; ⏎ çalma listesinin içini açar, şarkıyı çalar. Çalan şarkıda boşluk, satırdaki kapak düğmesi
    /// gibi duraklatır / devam ettirir.
    private func activate(at index: Int, with key: ActivationKey) {
        if spotify.isSearchActive {
            guard spotify.searchResults.indices.contains(index) else { return }
            let track = spotify.searchResults[index]
            if !togglesCurrent(track, with: key) { spotify.play(track) }
        } else if let playlist = browser.openPlaylist {
            guard browser.tracks.indices.contains(index) else { return }
            let track = browser.tracks[index]
            if !togglesCurrent(track, with: key) { browser.play(playlist, from: track.uri) }
        } else {
            guard browser.playlists.indices.contains(index) else { return }
            let playlist = browser.playlists[index]
            if key == .enter {
                browser.open(playlist)
                listIndex = 0
            } else {
                browser.play(playlist)
            }
        }
    }

    private func togglesCurrent(_ track: SpotifyTrack, with key: ActivationKey) -> Bool {
        let nowPlaying = NowPlaying.shared
        guard key == .space, nowPlaying.source == .spotify, nowPlaying.trackID == track.uri else { return false }
        nowPlaying.playPause()
        return true
    }
}
