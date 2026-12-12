//
//  MusicControls.swift
//  NotchPoint
//

import SwiftUI

/// Sağdaki baloncuk. Sözler açıkken yer kalmadığı için sadece ikon (adı üzerine gelince görünür).
/// `preview` verilirse üzerine gelince solunda AI'a gidecek sorunun tam metni görünür.
struct MusicBubble<Icon: View>: View {
    let title: String
    var isCompact = false
    var isActive = false
    var preview: String?
    @ViewBuilder let icon: () -> Icon
    let action: () -> Void

    @State private var isHovering = false
    @State private var showsPreview = false

    var body: some View {
        button
            .onHover { isHovering = $0 }
            // Fare üzerinden geçip giderken yanıp sönmesin diye kısa gecikme.
            .task(id: isHovering) {
                if isHovering {
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                }
                showsPreview = isHovering && preview != nil
            }
            // Sistem açılır kutusu (Dosyalar'daki favoriler menüsü gibi ayrı, camlı pencere):
            // panelin kenarına taşınca kesilmez.
            .popover(isPresented: $showsPreview, arrowEdge: .bottom) {
                PreviewCard(title: title, text: preview ?? "")
            }
    }

    private var button: some View {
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
        // Önizlemesi olanlarda adı zaten kartta yazıyor.
        .help(preview == nil ? title : "")
    }
}

/// AI baloncuğunun önizlemesi: gönderilecek soru.
struct PreviewCard: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(width: 260, alignment: .leading)
    }
}

struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    /// Aç/kapa düğmelerinde (karıştır, sıradakiler) açık hali yeşil.
    var isActive: Bool?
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
        .foregroundStyle(isActive == nil ? Color.white : (isActive == true ? Color.green : Color.white.opacity(0.6)))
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
