//
//  MusicControls.swift
//  NotchPoint
//

import SwiftUI

/// Sağdaki baloncuk. Sözler açıkken yer kalmadığı için sadece ikon (adı üzerine gelince görünür).
struct MusicBubble<Icon: View>: View {
    let title: String
    var isCompact = false
    var isActive = false
    @ViewBuilder let icon: () -> Icon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                icon()
                if !isCompact {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
            }
            .frame(minWidth: isCompact ? 18 : nil, minHeight: 18)
            .padding(.horizontal, isCompact ? 7 : 12)
            .padding(.vertical, isCompact ? 7 : 8)
            .background(.white.opacity(isActive ? 0.22 : 0.1), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .help(title)
    }
}

struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    /// Aç/kapa düğmelerinde (karıştır, tekrarla) açık hali `activeColor` renginde.
    var isActive: Bool?
    var activeColor: Color = .green
    var width: CGFloat = 36
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .frame(width: width, height: 32)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isActive == nil ? Color.white : (isActive == true ? activeColor : Color.white.opacity(0.6)))
    }
}

/// Albüm kapağı; kapak yoksa nota simgeli koyu kutu.
struct AlbumArtwork: View {
    let image: NSImage?
    let cornerRadius: CGFloat

    var body: some View {
        // Resim boyutu belirlemez, verilen kutuyu doldurup kırpılır: Spotify müzik videosu çalarken
        // kare kapak yerine 640×360 video karesi veriyor, kutudan taşıp yazıların altına giriyordu.
        Color.white.opacity(image == nil ? 0.08 : 0)
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "music.note")
                        .foregroundStyle(.tertiary)
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius))
    }
}
