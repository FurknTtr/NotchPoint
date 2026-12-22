//
//  SpotifyPlaylistsView.swift
//  NotchPoint
//

import AppKit
import SwiftUI

// Çalma listeleri görünümü (durum ve API: SpotifyPlaylists.swift).

private extension View {
    /// Klavyeyle seçili satırın çerçevesi.
    func rowKeyRing(_ isSelected: Bool) -> some View {
        overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.7), lineWidth: 1.5)
            }
        }
    }
}

struct SpotifyPlaylistsView: View {
    /// Klavyeyle seçili satır (arama alanı yönetir; `nil`: klavye bu listede değil).
    var keySelection: Int?
    /// Şarkıyı iki parmakla kaydırınca sıraya ekler (arama alanıyla ortak izleyici).
    let swipe: RowSwipeTracker<UUID>

    private let browser = SpotifyPlaylistBrowser.shared
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Group {
            if !SpotifyAuth.shared.canReadPlaylists {
                needsReconnect
            } else if let playlist = browser.openPlaylist {
                playlistTracks(playlist)
            } else {
                playlistList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { browser.reload() }
    }

    private var needsReconnect: some View {
        VStack(spacing: 6) {
            Text(loc("Çalma listelerin için Spotify bağlantısını bir kez yenile: Bağlantıyı kes → Spotify'a bağlan."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(loc("Ayarlar › Müzik")) {
                openSettings.openInFront(.music)
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var playlistList: some View {
        VStack(alignment: .leading, spacing: 2) {
            if browser.playlists.isEmpty {
                Text(browser.isLoading ? loc("Yükleniyor…") : browser.failed ? loc("Listeler alınamadı.") : loc("Çalma listesi yok."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 1) {
                            ForEach(Array(browser.playlists.enumerated()), id: \.element.id) { index, playlist in
                                PlaylistRow(playlist: playlist)
                                    .rowKeyRing(keySelection == index)
                                    .id(playlist.id)
                            }
                            if browser.canLoadMore {
                                Button(loc("Daha fazla"), action: browser.loadMore)
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.vertical, 4)
                            }
                        }
                    }
                    .scrollIndicators(.never)
                    .onChange(of: keySelection) { _, index in
                        guard let index, browser.playlists.indices.contains(index) else { return }
                        proxy.scrollTo(browser.playlists[index].id)
                    }
                }
            }
        }
    }

    private func playlistTracks(_ playlist: SpotifyPlaylist) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                SmallIconButton(symbol: "chevron.left", help: loc("Listelere dön"), action: browser.close)
                Text(playlist.name)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                SmallIconButton(symbol: "play.fill", help: loc("Listeyi baştan çal")) { browser.play(playlist) }
            }
            .padding(.horizontal, 4)

            if browser.tracks.isEmpty {
                Text(browser.isLoadingTracks ? loc("Yükleniyor…")
                     : browser.tracksUnavailable ? loc("Spotify bu listenin içini vermiyor; ▶ ile çalabilirsin.")
                     : loc("Liste boş."))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 1) {
                            ForEach(Array(browser.tracks.enumerated()), id: \.element.id) { index, track in
                                PlaylistTrackRow(number: index + 1, track: track) {
                                    browser.play(playlist, from: track.uri)
                                }
                                .rowKeyRing(keySelection == index)
                                .queueSwipe(track.id, tracker: swipe)
                                .id(track.id)
                            }
                            // Sona gelince sonraki 50 kendiliğinden yüklenir.
                            if browser.canLoadMoreTracks {
                                ProgressView()
                                    .controlSize(.mini)
                                    .padding(.vertical, 4)
                                    .onAppear { browser.loadMoreTracks() }
                            }
                        }
                    }
                    .scrollIndicators(.never)
                    .onChange(of: keySelection) { _, index in
                        guard let index, browser.tracks.indices.contains(index) else { return }
                        proxy.scrollTo(browser.tracks[index].id)
                    }
                }
            }
        }
    }
}

/// Liste satırı: tıklayınca şarkıları açılır; kapağın üstündeki ▶ listeyi baştan çalar.
private struct PlaylistRow: View {
    let playlist: SpotifyPlaylist
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 7) {
            Button {
                SpotifyPlaylistBrowser.shared.play(playlist)
            } label: {
                cover
                    .frame(width: 28, height: 28)
                    .overlay {
                        if isHovering {
                            Color.black.opacity(0.45)
                            Image(systemName: "play.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.white)
                        }
                    }
                    .clipShape(.rect(cornerRadius: 4))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(loc("Listeyi çal"))

            VStack(alignment: .leading, spacing: 0) {
                Text(playlist.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Text(playlist.subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            if isHovering {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(isHovering ? 0.08 : 0)))
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .onTapGesture { SpotifyPlaylistBrowser.shared.open(playlist) }
    }

    @ViewBuilder private var cover: some View {
        if playlist.isLiked {
            // Spotify'daki gibi mor zemin üstünde kalp.
            ZStack {
                LinearGradient(colors: [.indigo, .purple.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "heart.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.white)
            }
        } else {
            AsyncImage(url: playlist.imageURL) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                ZStack {
                    Color.white.opacity(0.08)
                    Image(systemName: "music.note.list")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }
}

/// Listedeki şarkı: tıklayınca o şarkıdan başlar, liste oradan devam eder. Çalan şarkı yeşil.
/// İki parmakla sağa/sola kaydırınca sıraya eklenir.
private struct PlaylistTrackRow: View {
    let number: Int
    let track: SpotifyTrack
    let onPlay: () -> Void
    @State private var isHovering = false

    private var isCurrent: Bool {
        NowPlaying.shared.source == .spotify && NowPlaying.shared.trackID == track.uri
    }

    var body: some View {
        HStack(spacing: 7) {
            Group {
                if isHovering {
                    Image(systemName: "play.fill").font(.system(size: 9))
                } else {
                    Text("\(number)").font(.system(size: 10).monospacedDigit())
                }
            }
            .foregroundStyle(isCurrent ? .green : .secondary)
            .frame(width: 20)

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
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(isHovering ? 0.08 : 0)))
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .onTapGesture(perform: onPlay)
        .help(loc("Bu şarkıdan çal"))
    }
}

private struct SmallIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 18, height: 18)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
