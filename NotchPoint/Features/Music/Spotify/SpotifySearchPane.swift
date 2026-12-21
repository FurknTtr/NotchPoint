//
//  SpotifySearchPane.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Müzik panelinin sağ alanında (sözlerin yerinde) Spotify araması. Yazdıkça ~0,3 sn sonra arar.
/// Sonuçta: kapağa basınca çalar (çalan şarkıda ⏸/▶), sağdaki düğme veya satırı iki parmakla
/// sağa/sola kaydırmak sıraya ekler; çift tık da çalar.
///
/// Klavye (`SpotifyPaneKeyboard`): yazı kutusunda ↓ listeye iner; listede ↑ ↓ gez · şarkıda ⏎ çal ·
/// çalma listesinde ⏎ aç, boşluk çal · açık listede ← geri; listenin başında ↑ kutuya döner.
/// ← → yandaki bloklara, kutuda ↑ / Esc büyütece çıkar (`onExit`).
struct SpotifySearchPane: View {
    /// Müzik sekmesi klavyeyle bu alana girince artar; yazı kutusu odaklanır.
    var focusRequest = 0
    /// Klavyeyle alandan çıkış ve yönü.
    var onExit: (MusicKeyNavigator.MoveDirection) -> Void = { _ in }

    private let spotify = SpotifyFeatures.shared
    private let browser = SpotifyPlaylistBrowser.shared
    private let keys = SpotifyPaneKeyboard.shared
    @Environment(\.openSettings) private var openSettings
    @FocusState private var isFieldFocused: Bool
    @State private var swipe = RowSwipeTracker<UUID>()

    var body: some View {
        Group {
            if !spotify.isConnected {
                notConnected
            } else {
                VStack(spacing: 4) {
                    searchField
                    if spotify.isSearchActive {
                        resultsList
                    } else {
                        // Deneme: kutu boşken kitaplıktaki çalma listeleri (SpotifyPlaylists.swift).
                        SpotifyPlaylistsView(keySelection: keys.listIndex, swipe: swipe)
                    }
                }
            }
        }
        .onChange(of: focusRequest) {
            isFieldFocused = true
            // Kutu odaklanınca bütün yazıyı seçiyor, sonraki harf onu silerdi; imleç sona alınır.
            Task { (NSApp.keyWindow?.firstResponder as? NSTextView)?.moveToEndOfDocument(nil) }
        }
        .onChange(of: isFieldFocused) { _, focused in keys.isFieldFocused = focused }
        // İçerik değişince (yeni arama, liste açıldı/kapandı) seçim yazıya döner.
        .onChange(of: spotify.searchText) { keys.resetSelection() }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear {
            keys.start(onExit: onExit)
            // Arama sonuçları ve açık çalma listesinin şarkıları aynı izleyiciyi kullanır.
            swipe.start { id in
                let tracks = spotify.searchResults + browser.tracks
                guard let track = tracks.first(where: { $0.id == id }) else { return }
                spotify.addToQueue(track)
            }
        }
        .onDisappear {
            keys.stop()
            swipe.stop()
        }
    }

    private var notConnected: some View {
        VStack(spacing: 6) {
            Text(loc("Arama için Spotify'a bağlan."))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Button(loc("Ayarlar › Müzik")) {
                openSettings.openInFront(.music)
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var searchField: some View {
        @Bindable var spotify = spotify
        return HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(loc("Spotify'da ara"), text: $spotify.searchText)
                .textFieldStyle(.plain)
                .focused($isFieldFocused)
            if spotify.isSearching {
                ProgressView().controlSize(.mini)
            } else if spotify.isSearchActive {
                Button {
                    spotify.searchText = ""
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
                    ForEach(Array(spotify.searchResults.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track, swipe: swipe, isKeySelected: keys.listIndex == index)
                            .id(track.id)
                    }
                    if spotify.canLoadMoreResults {
                        Button(loc("Daha fazla"), action: spotify.loadMoreResults)
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    }
                }
            }
            .scrollIndicators(.never)
            .onChange(of: keys.listIndex) { _, index in
                guard let index, spotify.searchResults.indices.contains(index) else { return }
                proxy.scrollTo(spotify.searchResults[index].id)
            }
        }
    }
}

/// Bir sonuç satırı: küçük kapak, ad, sanatçı.
private struct TrackRow: View {
    let track: SpotifyTrack
    let swipe: RowSwipeTracker<UUID>
    /// Klavyeyle seçili (çerçeve).
    var isKeySelected = false

    @State private var isHovering = false

    private var nowPlaying: NowPlaying { .shared }
    /// Bu satır şu an çalan şarkı mı (Spotify'ın bildirdiği şarkı adresiyle).
    private var isCurrent: Bool { nowPlaying.source == .spotify && nowPlaying.trackID == track.uri }

    var body: some View {
        HStack(spacing: 7) {
            artworkButton

            VStack(alignment: .leading, spacing: 0) {
                Text(track.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isCurrent ? .green : .primary)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            if isHovering {
                Button {
                    SpotifyFeatures.shared.addToQueue(track)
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
        .queueSwipe(track.id, tracker: swipe)
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .onTapGesture(count: 2) { SpotifyFeatures.shared.play(track) }
    }

    /// Kapak = çal düğmesi. Çalan şarkıda ⏸ / ▶ (duraklat / devam).
    private var artworkButton: some View {
        Button {
            if isCurrent {
                nowPlaying.playPause()
            } else {
                SpotifyFeatures.shared.play(track)
            }
        } label: {
            AsyncImage(url: track.imageURL) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Color.white.opacity(0.08)
            }
            .frame(width: 28, height: 28)
            .overlay {
                if isHovering {
                    Color.black.opacity(0.45)
                    Image(systemName: isCurrent && nowPlaying.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .clipShape(.rect(cornerRadius: 4))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(isCurrent && nowPlaying.isPlaying ? loc("Duraklat") : loc("Çal"))
    }
}
