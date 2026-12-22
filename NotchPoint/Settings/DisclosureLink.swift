//
//  DisclosureLink.swift
//  NotchPoint
//

import SwiftUI

/// Ayarlar'da ayrıntıyı aynı sayfada açıp kapatan mavi yazı (ör. "Client ID'yi nasıl alırım?").
struct DisclosureLink: View {
    let title: String
    @Binding var isExpanded: Bool

    var body: some View {
        Button {
            withAnimation { isExpanded.toggle() }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                // Sağa bakan ok başka bir yere (siteye) götürecekmiş gibi duruyordu; aşağı bakan burada açılacağını söyler.
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
        }
        .buttonStyle(.link)
    }
}
