//
//  LyricsView.swift
//  NotchPoint
//

import SwiftUI

/// Müzik sekmesinin sağındaki söz alanı. Zamanlı sözlerde o an söylenen satır vurgulanır ve
/// ortaya kaydırılır; düz sözler sadece kaydırılabilir metin.
struct LyricsView: View {
    private let store = LyricsStore.shared
    private let nowPlaying = NowPlaying.shared

    var body: some View {
        Group {
            switch store.state {
            case .idle, .loading:
                message(loc("Sözler aranıyor…"), showsProgress: true)
            case .notFound:
                message(loc("Bu şarkının sözleri bulunamadı."))
            case .failed:
                message(loc("Sözler alınamadı (internet bağlantısı?)."))
            case .loaded(let lyrics):
                if lyrics.isSynced {
                    syncedLyrics(lyrics)
                } else {
                    plainLyrics(lyrics)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: nowPlaying.trackID) { store.load(for: nowPlaying) }
    }

    private func syncedLyrics(_ lyrics: Lyrics) -> some View {
        // Konum yeniden okununca/atlanınca (duraklatılmışken de) satır güncellensin.
        let _ = nowPlaying.positionRevision
        // Sayaç sadece sözler ekrandayken ve şarkı çalarken işler (saniyede 4 kez). Liste ise
        // sadece söylenen satır değişince yeniden çizilir (`.equatable()`).
        return TimelineView(.animation(minimumInterval: 0.25, paused: !nowPlaying.isPlaying)) { context in
            SyncedLyricsList(
                lines: lyrics.synced,
                current: lyrics.lineIndex(at: nowPlaying.position(at: context.date))
            )
            .equatable()
        }
        .task(id: nowPlaying.trackID) {
            // İleri/geri sarmayı yakalamak için konum arada bir uygulamadan yeniden okunur.
            nowPlaying.syncPosition()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                if nowPlaying.isPlaying { nowPlaying.syncPosition() }
            }
        }
    }

    private func plainLyrics(_ lyrics: Lyrics) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(lyrics.plain.indices, id: \.self) { index in
                    Text(lyrics.plain[index])
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.never)
    }

    private func message(_ text: String, showsProgress: Bool = false) -> some View {
        HStack(spacing: 6) {
            if showsProgress { ProgressView().controlSize(.mini) }
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }
}

/// Zamanlı söz listesi. Satıra tıklanınca şarkı o satırın saniyesine atlar.
private struct SyncedLyricsList: View, Equatable {
    let lines: [Lyrics.Line]
    let current: Int?

    @State private var hoveredIndex: Int?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.current == rhs.current && lhs.lines == rhs.lines
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(lines.indices, id: \.self) { index in
                        Text(lines[index].text)
                            .font(.system(size: 13, weight: index == current ? .semibold : .regular))
                            .foregroundStyle(.white.opacity(opacity(for: index)))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                            .onHover { hoveredIndex = $0 ? index : (hoveredIndex == index ? nil : hoveredIndex) }
                            .onTapGesture { NowPlaying.shared.seek(to: lines[index].time) }
                            .id(index)
                    }
                }
                // Baştaki ve sondaki satırlar da ortaya gelebilsin.
                .padding(.vertical, 50)
            }
            .scrollIndicators(.never)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.2),
                        .init(color: .black, location: 0.8),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .onAppear { proxy.scrollTo(current ?? 0, anchor: .center) }
            .onChange(of: current) { _, index in
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(index ?? 0, anchor: .center)
                }
            }
        }
    }

    /// Söylenen satır tam beyaz; üzerine gelinen (tıklanabilir olduğu belli olsun) yarı; diğerleri soluk.
    private func opacity(for index: Int) -> Double {
        if index == current { return 1 }
        return index == hoveredIndex ? 0.7 : 0.4
    }
}
