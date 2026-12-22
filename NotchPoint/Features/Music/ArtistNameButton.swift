//
//  ArtistNameButton.swift
//  NotchPoint
//

import SwiftUI

/// Müzik sekmesinde şarkı adının altındaki sanatçı adı: basınca Spotify'da ya da Müzik'te profili açılır
/// (`ArtistProfile`); birden çok sanatçıda önce küçük listeden seçilir. Boştayken düz yazı gibi durur, imleç gelince beyazlaşır.
struct ArtistNameButton: View {
    let name: String
    @Bindable private var profile = ArtistProfile.shared
    @State private var isHovered = false

    var body: some View {
        Button(action: profile.showArtist) {
            Text(name)
                .font(.system(size: 13))
                .foregroundStyle(isHovered ? .primary : .secondary)
                .lineLimit(1)
                .opacity(profile.isLoading ? 0.5 : 1)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { isHovered = $0 }
        .help(loc("Sanatçının profilini aç"))
        .popover(isPresented: choicesShown, arrowEdge: .bottom) { choices }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(profile.choices) { artist in
                Button(artist.name) { profile.open(artist) }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
        }
        .padding(6)
        .frame(minWidth: 140)
    }

    private var choicesShown: Binding<Bool> {
        Binding(
            get: { !profile.choices.isEmpty },
            set: { if !$0 { profile.choices = [] } }
        )
    }
}
