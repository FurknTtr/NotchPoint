//
//  AppleMusicPlaylistsView.swift
//  NotchPoint
//

import SwiftUI

// Çalma listeleri görünümü (durum ve komutlar: AppleMusicPlaylists.swift).

struct AppleMusicPlaylistsView: View {
    /// Klavyeyle seçili satır (arama alanı yönetir; `nil`: klavye bu listede değil).
    var keySelection: Int?
    /// Şarkıyı iki parmakla kaydırınca sıraya ekler (arama alanıyla ortak izleyici).
    let swipe: RowSwipeTracker<UUID>

    private let browser = AppleMusicPlaylistBrowser.shared

    var body: some View {
        Group {
            if let playlist = browser.openPlaylist {
                playlistTracks(playlist)
            } else if browser.playlists.isEmpty {
                message(browser.isLoading ? loc("Yükleniyor…") : browser.failed ? loc("Listeler alınamadı.") : loc("Çalma listesi yok."))
            } else {
                rows(browser.playlists) { index, playlist in
                    PlaylistRow(playlist: playlist, isKeySelected: keySelection == index)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { browser.reload() }
    }

    private func playlistTracks(_ playlist: AppleMusicPlaylist) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                smallButton("chevron.left", help: loc("Listelere dön"), action: browser.close)
                Text(playlist.name)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                smallButton("play.fill", help: loc("Listeyi baştan çal")) { browser.play(playlist) }
            }
            .padding(.horizontal, 4)

            if browser.tracks.isEmpty {
                message(browser.isLoadingTracks ? loc("Yükleniyor…") : browser.tracksFailed ? loc("Listeler alınamadı.") : loc("Liste boş."))
            } else {
                rows(browser.tracks) { index, track in
                    PlaylistTrackRow(number: index + 1, track: track, isKeySelected: keySelection == index) {
                        browser.play(playlist, from: track)
                    }
                    .queueSwipe(track.id, tracker: swipe)
                }
            }
        }
    }

    /// Kaydırılan satırlar; klavyeyle seçilen görünür kalır, açık listede sona gelince sonraki 50 yüklenir.
    private func rows<Item: Identifiable, Row: View>(_ items: [Item], @ViewBuilder row: @escaping (Int, Item) -> Row) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        row(index, item).id(item.id)
                    }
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
                guard let index, items.indices.contains(index) else { return }
                proxy.scrollTo(items[index].id)
            }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func smallButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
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

/// Satırın zemini ve klavye çerçevesi; iki satır türü de kullanır.
private struct RowStyle: ViewModifier {
    let isHovering: Bool
    let isKeySelected: Bool

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(isHovering ? 0.08 : 0)))
            .contentShape(.rect)
            .overlay {
                if isKeySelected {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.7), lineWidth: 1.5)
                }
            }
    }
}

/// Liste satırı: tıklayınca şarkıları açılır; kapağın üstündeki ▶ listeyi baştan çalar.
private struct PlaylistRow: View {
    let playlist: AppleMusicPlaylist
    let isKeySelected: Bool
    @State private var isHovering = false

    private var browser: AppleMusicPlaylistBrowser { .shared }

    var body: some View {
        HStack(spacing: 7) {
            Button {
                browser.play(playlist)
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

            Text(playlist.name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)

            Spacer(minLength: 2)

            if isHovering {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .modifier(RowStyle(isHovering: isHovering, isKeySelected: isKeySelected))
        .onHover { isHovering = $0 }
        .onTapGesture { browser.open(playlist) }
        .onAppear { browser.loadCover(of: playlist) }
    }

    @ViewBuilder private var cover: some View {
        if let image = browser.covers[playlist.id] {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                Color.white.opacity(0.08)
                Image(systemName: "music.note.list")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

/// Listedeki şarkı: tıklayınca o şarkıdan başlar, liste oradan devam eder. Çalan şarkı pembe.
/// İki parmakla sağa/sola kaydırınca sıraya eklenir.
private struct PlaylistTrackRow: View {
    let number: Int
    let track: AppleMusicPlaylistTrack
    let isKeySelected: Bool
    let onPlay: () -> Void
    @State private var isHovering = false

    private var isCurrent: Bool { AppleMusicPlaylistBrowser.shared.isCurrent(track) }

    var body: some View {
        HStack(spacing: 7) {
            Group {
                if isHovering {
                    Image(systemName: "play.fill").font(.system(size: 9))
                } else {
                    Text("\(number)").font(.system(size: 10).monospacedDigit())
                }
            }
            .foregroundStyle(isCurrent ? .pink : .secondary)
            .frame(width: 20)

            VStack(alignment: .leading, spacing: 0) {
                Text(track.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isCurrent ? .pink : .primary)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)
        }
        .modifier(RowStyle(isHovering: isHovering, isKeySelected: isKeySelected))
        .onHover { isHovering = $0 }
        .onTapGesture(perform: onPlay)
        .help(loc("Bu şarkıdan çal"))
    }
}
