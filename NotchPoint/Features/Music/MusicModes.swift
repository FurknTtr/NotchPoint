//
//  MusicModes.swift
//  NotchPoint
//

import SwiftUI

/// Tekrar modu, iki kaynakta da aynı üç hal. Yazılışları Spotify Web API'sinin değerleri.
nonisolated enum MusicRepeatMode: String, Sendable {
    /// `context`: çalan albüm / liste / Beğenilenler başa döner (Müzik'te "all").
    case off, context, track
}

/// Müzik sekmesindeki karıştır / tekrarla / beğen düğmeleri için kaynaktan bağımsız arayüz:
/// Spotify çalarken `SpotifyFeatures`'a, Apple Music çalarken `AppleMusicFeatures`'a gider.
/// Değer `nil` ise o düğme gösterilmez (ör. Spotify'a bağlı değilken tekrarla / beğen).
struct MusicModes {
    let source: NowPlaying.Source?

    private var spotify: SpotifyFeatures { .shared }
    private var appleMusic: AppleMusicFeatures { .shared }

    var isShuffling: Bool? {
        switch source {
        case .spotify: spotify.isShuffling
        case .appleMusic: appleMusic.isShuffling
        case nil: nil
        }
    }

    /// Tekrarla ve beğen Spotify bağlantısı ister. Son bilinen değer bağlantı kesilince de hafızada kalabildiği için
    /// bağlantıya burada bakılır: kesildiği an `nil` olur, düğmeler kilitli görünür.
    var repeatMode: MusicRepeatMode? {
        switch source {
        case .spotify: spotify.isConnected ? spotify.repeatMode : nil
        case .appleMusic: appleMusic.repeatMode
        case nil: nil
        }
    }

    var isLiked: Bool? {
        switch source {
        case .spotify: spotify.isConnected ? spotify.isLiked : nil
        // Basılan şarkının favori olup olmadığı Müzik başlatınca belli olur; o ana kadar yıldız gösterilmez.
        case .appleMusic: NowPlaying.shared.isPreviewing ? nil : appleMusic.isFavorite
        case nil: nil
        }
    }

    // MARK: - Görünüş

    /// Açık düğmelerin (beğen, karıştır, tekrarla) rengi: Spotify yeşil, Apple Music pembe-kırmızı (yıldızla aynı).
    var accentColor: Color { source == .appleMusic ? .pink : .green }

    /// Spotify'da kalp, Müzik'te yıldız (Müzik uygulaması "Favori"yi yıldızla gösteriyor).
    func likeSymbol(isLiked: Bool) -> String {
        let base = source == .appleMusic ? "star" : "heart"
        return isLiked ? base + ".fill" : base
    }

    func likeHelp(isLiked: Bool) -> String {
        if source == .appleMusic {
            return isLiked ? loc("Favorilerden çıkar") : loc("Favorilere ekle")
        }
        return isLiked ? loc("Beğenilenlerden çıkar") : loc("Beğenilenlere ekle")
    }

    // MARK: - Düğmeler

    func toggleShuffle() {
        switch source {
        case .spotify: spotify.toggleShuffle()
        case .appleMusic: appleMusic.toggleShuffle()
        case nil: break
        }
    }

    func cycleRepeatMode() {
        switch source {
        case .spotify: spotify.cycleRepeatMode()
        case .appleMusic: appleMusic.cycleRepeatMode()
        case nil: break
        }
    }

    func toggleLike() {
        switch source {
        case .spotify: spotify.toggleLike()
        case .appleMusic: appleMusic.toggleFavorite()
        case nil: break
        }
    }
}
