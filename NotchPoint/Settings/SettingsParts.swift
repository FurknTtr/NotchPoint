//
//  SettingsParts.swift
//  NotchPoint
//

import SwiftUI

/// Renkli karedeki sekme simgesi (sol liste, öngörü satırları). Renkler çentikteki sekmelerle aynı.
struct SettingsIcon: View {
    let page: SettingsRouter.Page

    var body: some View {
        Image(systemName: page.symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(RoundedRectangle(cornerRadius: 6).fill(page.tint))
    }
}

/// Yanında küçük "?" olan ayar adı. Uzun açıklama sayfada yer kaplamaz, basınca baloncukta açılır.
struct HelpLabel: View {
    let title: String
    let help: String

    @State private var isShowingHelp = false

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            HelpLink { isShowingHelp = true }
                .controlSize(.mini)
                .popover(isPresented: $isShowingHelp, arrowEdge: .bottom) {
                    Text(help)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: 300, alignment: .leading)
                        .padding(14)
                }
        }
    }
}

/// Sekmenin çentik panelindeki boyutu: Orta / Büyük.
struct PanelSizePicker: View {
    let tab: NotchTab
    private let settings = AppSettings.shared

    var body: some View {
        Picker(loc("Panel boyutu"), selection: Binding(
            get: { settings.panelSize(for: tab) },
            set: { settings.setPanelSize($0, for: tab) }
        )) {
            ForEach(PanelSize.allCases) { size in
                Text(size.title).tag(size)
            }
        }
        .pickerStyle(.segmented)
    }
}
