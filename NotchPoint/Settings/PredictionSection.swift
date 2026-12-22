//
//  PredictionSection.swift
//  NotchPoint
//

import SwiftUI

/// Ayarlar › Genel'deki "Çentik açma öngörüsü": imleç gelince çentiğin, en son olan şeye göre hangi sekmeden
/// açılacağı (`LatestEvent`). Tek özellik olduğu için dört sekmenin ayarı burada bir arada durur.
struct PredictionSection: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Section {
            Toggle(isOn: $settings.filesOpensOnEvents) {
                label(.files) { Text(NotchTab.files.title) } detail: { loc("Dosya inince ya da ekran görüntüsü / kaydı alınınca") }
            }
            Picker(selection: $settings.clipboardOpenCopies) {
                Text(loc("Her kopyalamada")).tag(1)
                Text(loc("2 veya daha fazla kopyalamada")).tag(2)
                Text(loc("Hiç")).tag(0)
            } label: {
                label(.clipboard) {
                    HelpLabel(
                        title: NotchTab.clipboard.title,
                        help: loc("\"2 veya daha fazla\" seçiliyse 10 dakika içinde en az iki kopyalama gerekir, tek kopyalama sayılmaz. Sayım Pano'yu görünce sıfırlanır.")
                    )
                } detail: {
                    loc("Başka bir uygulamada kopyalama yapınca")
                }
            }
            Toggle(isOn: $settings.aiOpensOnNotice) {
                label(.ai) { Text(NotchTab.ai.title) } detail: { loc("Ajan izin isteyince, soru sorunca ya da işi bitince") }
            }
            Toggle(isOn: $settings.musicOpensOnMediaKeys) {
                label(.music) { Text(NotchTab.music.title) } detail: { loc("Medya tuşlarına basınca (F7, F8, F9)") }
            }
        } header: {
            Text(loc("Çentik açma öngörüsü"))
        } footer: {
            Text(loc("İmleç gelince çentik, en son olan şeye göre ilgili sekmeden açılır. Dışarıdan dosya sürükleyince her zaman Dosyalar açılır."))
                .foregroundStyle(.secondary)
        }
    }

    private func label(_ page: SettingsRouter.Page, @ViewBuilder title: () -> some View,
                       detail: () -> String) -> some View {
        HStack(spacing: 10) {
            SettingsIcon(page: page)
            VStack(alignment: .leading, spacing: 1) {
                title()
                Text(detail())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
