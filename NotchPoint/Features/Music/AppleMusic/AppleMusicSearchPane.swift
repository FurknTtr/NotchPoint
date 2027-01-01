//
//  AppleMusicSearchPane.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Müzik panelinin sağ alanında (sözlerin yerinde) Apple Music araması; düzeni Spotify aramasıyla aynı
/// (`SpotifySearchPane`). Kapağa basınca ya da çift tıkla şarkı Müzik uygulamasında çalar, sağdaki
/// düğme ya da satırı iki parmakla kaydırmak sıraya ekler; kutu boşken çalma listeleri.
struct AppleMusicSearchPane: View {
    /// Müzik sekmesi klavyeyle bu alana girince artar; yazı kutusu odaklanır.
    var focusRequest = 0
    /// Klavyeyle alandan çıkış ve yönü.
    var onExit: (MusicKeyNavigator.MoveDirection) -> Void = { _ in }

    private let search = AppleMusicSearch.shared
    private let keys = AppleMusicSearchKeyboard.shared
    @FocusState private var isFieldFocused: Bool
    @State private var swipe = RowSwipeTracker<UUID>()

    var body: some View {
        VStack(spacing: 4) {
            searchField
            if search.needsPermission {
                permissionNotice
            } else if let message = search.searchMessage {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if search.isSearchActive {
                resultsList
            } else {
                AppleMusicPlaylistsView(keySelection: keys.listIndex, swipe: swipe)
            }
        }
        .onChange(of: focusRequest) {
            isFieldFocused = true
            // Kutu odaklanınca bütün yazıyı seçiyor, sonraki harf onu silerdi; imleç sona alınır.
            Task { (NSApp.keyWindow?.firstResponder as? NSTextView)?.moveToEndOfDocument(nil) }
        }
        .onChange(of: isFieldFocused) { _, focused in keys.isFieldFocused = focused }
        .onChange(of: search.searchText) { keys.resetSelection() }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear {
            search.paneDidAppear()
            keys.start(onExit: onExit)
            // Arama sonuçları ve açık çalma listesinin şarkıları aynı izleyiciyi kullanır.
            swipe.start { id in
                if let song = search.searchResults.first(where: { $0.id == id }) {
                    search.addToQueue(song)
                } else if let track = AppleMusicPlaylistBrowser.shared.tracks.first(where: { $0.id == id }) {
                    search.addToQueue(track)
                }
            }
        }
        .onDisappear {
            keys.stop()
            swipe.stop()
        }
    }

    private var permissionNotice: some View {
        VStack(spacing: 6) {
            Text(loc("Arama için Apple Music izni gerekiyor. Sistem Ayarları'nda NotchPoint'i aç."))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(loc("Sistem Ayarları"), action: search.openPermissionSettings)
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var searchField: some View {
        @Bindable var search = search
        return HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(loc("Apple Music'te ara"), text: $search.searchText)
                .textFieldStyle(.plain)
                .focused($isFieldFocused)
            if search.isSearching {
                ProgressView().controlSize(.mini)
            } else if search.isSearchActive {
                Button {
                    search.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(loc("Aramayı temizle"))
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.1)))
        // Büyütece basınca hemen yazılabilsin.
        .onAppear { isFieldFocused = true }
    }

    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(Array(search.searchResults.enumerated()), id: \.element.id) { index, song in
                        SongRow(song: song, swipe: swipe, isKeySelected: keys.listIndex == index)
                            .id(song.id)
                    }
                    if search.canLoadMoreResults {
                        Button(loc("Daha fazla"), action: search.loadMoreResults)
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    }
                }
            }
            .scrollIndicators(.never)
            .onChange(of: keys.listIndex) { _, index in
                guard let index, search.searchResults.indices.contains(index) else { return }
                proxy.scrollTo(search.searchResults[index].id)
            }
        }
    }
}

/// Bir sonuç satırı: küçük kapak, ad, sanatçı.
private struct SongRow: View {
    let song: AppleMusicSong
    let swipe: RowSwipeTracker<UUID>
    /// Klavyeyle seçili (çerçeve).
    var isKeySelected = false

    @State private var isHovering = false

    private var search: AppleMusicSearch { .shared }
    private var isStarting: Bool { search.startingSongID == song.id }
    /// Yeni şarkı başlarken eski şarkının satırı seçili kalmaz.
    private var isCurrent: Bool { search.startingSongID == nil ? search.isCurrent(song) : isStarting }
    private var showsPause: Bool { isCurrent && NowPlaying.shared.isPlaying }

    var body: some View {
        HStack(spacing: 7) {
            artworkButton

            VStack(alignment: .leading, spacing: 0) {
                Text(song.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isCurrent ? .pink : .primary)
                    .lineLimit(1)
                Text(song.artist)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            if isHovering {
                Button {
                    search.addToQueue(song)
                } label: {
                    Image(systemName: "text.line.last.and.arrowtriangle.forward")
                        .font(.system(size: 11))
                        .frame(width: 22, height: 22)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .help(loc("Sıraya ekle (veya satırı iki parmakla kaydır)"))
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(isHovering ? 0.08 : 0)))
        .overlay {
            if isKeySelected {
                RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.7), lineWidth: 1.5)
            }
        }
        .queueSwipe(song.id, tracker: swipe)
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .onTapGesture(count: 2) { search.play(song) }
    }

    /// Kapak = çal düğmesi. Çalan şarkıda ⏸ / ▶ (duraklat / devam).
    private var artworkButton: some View {
        Button {
            search.playOrToggle(song)
        } label: {
            AsyncImage(url: song.imageURL) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Color.white.opacity(0.08)
            }
            .frame(width: 28, height: 28)
            .overlay {
                if isStarting {
                    Color.black.opacity(0.45)
                    ProgressView().controlSize(.mini)
                } else if isHovering {
                    Color.black.opacity(0.45)
                    Image(systemName: showsPause ? "pause.fill" : "play.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .clipShape(.rect(cornerRadius: 4))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(showsPause ? loc("Duraklat") : loc("Çal"))
    }
}
