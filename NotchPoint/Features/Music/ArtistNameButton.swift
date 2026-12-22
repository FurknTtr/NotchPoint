//
//  ArtistNameButton.swift
//  NotchPoint
//

import SwiftUI

/// Müzik sekmesinde şarkı adının altındaki sanatçı adı: basınca Spotify'da ya da Müzik'te profili açılır
/// (`ArtistProfile`); birden çok sanatçıda önce küçük listeden seçilir. Boştayken düz yazı gibi durur, imleç gelince beyazlaşır;
/// sığmıyorsa kayar (`MarqueeText`).
struct ArtistNameButton: View {
    @Bindable private var profile = ArtistProfile.shared
    @State private var isHovered = false

    var body: some View {
        Button(action: profile.showArtist) {
            MarqueeText(profile.displayName, font: .system(size: 13))
                .foregroundStyle(isHovered ? .primary : .secondary)
                .opacity(profile.isLoading ? 0.5 : 1)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { isHovered = $0 }
        .help(loc("Sanatçının profilini aç"))
        // Seçim listesi panelin içinde açılır (`ArtistChoicesOverlay`): ayrı pencerede (popover) imleç olayları çentik
        // paneliyle çekişiyor, satırlar her harekette "geldi/gitti" arasında gidip geliyordu (ölçüldü, 2026-12-22).
        .anchorPreference(key: ArtistNameAnchorKey.self, value: .bounds) { $0 }
    }
}

struct ArtistNameAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// Birden çok sanatçılı şarkıda adın altında açılan liste. Müzik sekmesinin üstüne serilir; listenin dışına basınca kapanır.
struct ArtistChoicesOverlay: View {
    let anchor: Anchor<CGRect>?
    private let profile = ArtistProfile.shared

    var body: some View {
        GeometryReader { proxy in
            if let anchor, !profile.choices.isEmpty {
                let name = proxy[anchor]
                ZStack(alignment: .topLeading) {
                    // Görünmez ama basılabilir: dışarı basınca liste kapanır, alttaki düğmeye basılmaz.
                    Rectangle()
                        .fill(.clear)
                        .contentShape(.rect)
                        .onTapGesture { profile.choices = [] }
                    choices
                        .offset(x: name.minX - 6, y: name.maxY + 4)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                }
            }
        }
        .animation(.easeOut(duration: 0.15), value: profile.choices)
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(profile.choices) { artist in
                ArtistChoiceRow(name: artist.name) { profile.open(artist) }
            }
        }
        .padding(5)
        .frame(minWidth: 140, alignment: .leading)
        .fixedSize()
        .background(.ultraThickMaterial, in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
    }
}

/// Seçim listesinde bir sanatçı; imleç gelince satır hafifçe parlar.
private struct ArtistChoiceRow: View {
    let name: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(name)
                .font(.system(size: 13))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(isHovered ? 0.14 : 0), in: .rect(cornerRadius: 6))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
    }
}
