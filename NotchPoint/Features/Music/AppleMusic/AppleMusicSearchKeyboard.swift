//
//  AppleMusicSearchKeyboard.swift
//  NotchPoint
//

import AppKit
import Carbon.HIToolbox

/// Apple Music aramasında klavye; Spotify aramasındakiyle aynı tuşlar (`SpotifyPaneKeyboard`).
/// Yazı kutusu ↑ ↓ ⏎ tuşlarını kendisi yuttuğu için tuşlar uygulama seviyesinde, kutu odaktayken yakalanır.
///
/// - Yazarken: ↓ listeye iner · ↑ / Esc büyütece çıkar · yazının başında ← / sonunda → alandan çıkar.
/// - Listede (`listIndex`): ↑ ↓ gez · ⏎ şarkıyı çalar, çalma listesini açar · boşluk çalar (çalan şarkıda duraklat /
///   devam) · açık listede ← geri, değilse ← ve → alandan çıkar · en üstte ↑ / Esc yazıya döner · harf yazınca yazıya döner.
@Observable
final class AppleMusicSearchKeyboard {
    static let shared = AppleMusicSearchKeyboard()

    /// Klavyeyle seçili satır; `nil`: yazı kutusunda yazılıyor.
    private(set) var listIndex: Int?
    /// Yazı kutusu odakta mı (görünüm bildirir). Değilse tuşlara dokunulmaz.
    var isFieldFocused = false

    @ObservationIgnored private var onExit: (MusicKeyNavigator.MoveDirection) -> Void = { _ in }
    @ObservationIgnored private var monitor: Any?

    private let search = AppleMusicSearch.shared
    private let browser = AppleMusicPlaylistBrowser.shared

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

    /// Yeni aramada seçim yazıya döner.
    func resetSelection() { listIndex = nil }

    /// `true`: tuş burada işlendi (yazı kutusuna gitmez).
    private func handle(_ keyCode: Int) -> Bool {
        guard isFieldFocused, NSApp.keyWindow is NotchPanel else { return false }

        guard let index = listIndex else {
            switch keyCode {
            case kVK_DownArrow: if listCount > 0 { listIndex = 0 }
            case kVK_UpArrow, kVK_Escape: exit(.up)
            case kVK_LeftArrow where isCursorAtEdge(.left): exit(.left)
            case kVK_RightArrow where isCursorAtEdge(.right): exit(.right)
            default: return false
            }
            return true
        }

        switch keyCode {
        case kVK_DownArrow:
            listIndex = min(index + 1, max(listCount - 1, 0))
            // Açık listede son satıra gelince sonrakiler yüklensin (kaydırmayla aynı).
            if isPlaylistOpen, listIndex == listCount - 1 { browser.loadMoreTracks() }
        case kVK_UpArrow: listIndex = index > 0 ? index - 1 : nil
        case kVK_Return, kVK_ANSI_KeypadEnter: activate(at: index, isSpace: false)
        case kVK_Space: activate(at: index, isSpace: true)
        case kVK_LeftArrow where isPlaylistOpen:
            browser.close()
            listIndex = 0
        case kVK_LeftArrow: exit(.left)
        case kVK_RightArrow: exit(.right)
        case kVK_Escape: listIndex = nil
        default:
            // Başka bir tuş (harf vb.): yazıya dön, tuş kutuya gitsin.
            listIndex = nil
            return false
        }
        return true
    }

    private var isPlaylistOpen: Bool { !search.isSearchActive && browser.openPlaylist != nil }

    /// O an gösterilen listedeki satır sayısı.
    private var listCount: Int {
        if search.isSearchActive { return search.searchResults.count }
        return isPlaylistOpen ? browser.tracks.count : browser.playlists.count
    }

    /// Boşluk hep çalar (çalan şarkıda duraklat / devam); ⏎ şarkıyı çalar, çalma listesinin içini açar.
    private func activate(at index: Int, isSpace: Bool) {
        guard index < listCount else { return }
        if search.isSearchActive {
            let song = search.searchResults[index]
            if isSpace { search.playOrToggle(song) } else { search.play(song) }
        } else if let playlist = browser.openPlaylist {
            let track = browser.tracks[index]
            if isSpace, browser.isCurrent(track) { NowPlaying.shared.playPause() } else { browser.play(playlist, from: track) }
        } else if isSpace {
            browser.play(browser.playlists[index])
        } else {
            browser.open(browser.playlists[index])
            listIndex = 0
        }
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
}
