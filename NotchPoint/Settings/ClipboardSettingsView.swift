//
//  ClipboardSettingsView.swift
//  NotchPoint
//

import SwiftUI

struct ClipboardSettingsView: View {
    @Bindable private var settings = AppSettings.shared
    private let store = ClipboardStore.shared

    @State private var isConfirmingClear = false
    @State private var translationLanguages: [Locale.Language] = []

    var body: some View {
        Form {
            Section(loc("Görünüm")) {
                PanelSizePicker(tab: .clipboard)
            }

            Section {
                Picker(selection: $settings.translationTargetLanguage) {
                    // Liste yüklenmeden de mevcut seçim görünsün.
                    if !translationLanguages.contains(where: { $0.minimalIdentifier == settings.translationTargetLanguage }) {
                        Text(ClipboardTranslationView.displayName(Locale.Language(identifier: settings.translationTargetLanguage)))
                            .tag(settings.translationTargetLanguage)
                    }
                    ForEach(translationLanguages, id: \.self) { language in
                        Text(ClipboardTranslationView.displayName(language))
                            .tag(language.minimalIdentifier)
                    }
                } label: {
                    HelpLabel(
                        title: loc("Çevrilecek dil"),
                        help: loc("Metin zaten bu dildeyse İngilizceye çevrilir. Dili çeviri ekranında da değiştirebilirsin. Çeviri tamamen cihazda yapılır; bir dil ilk kez kullanılırken macOS dil paketini indirmek için onay ister.")
                    )
                }
            } header: {
                Text(loc("Çeviri"))
            } footer: {
                Text(loc("Karta sağ tıklayıp \"Çevir\" deyince bu dile çevrilir."))
                    .foregroundStyle(.secondary)
            }

            Section {
                Stepper(value: $settings.clipboardWordLimit, in: 10...2000, step: 10) {
                    LabeledContent(loc("Kelime sınırı"), value: loc("\(settings.clipboardWordLimit) kelime"))
                }
            } header: {
                Text(loc("Uzun metinler"))
            } footer: {
                Text(loc("Bu sınırı geçen metinler dosya olarak da kaydedilir (.txt, .rtf ya da .rtfd) ve panelden sürüklenebilir."))
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent(loc("Kayıtlı öğe"), value: "\(store.unpinnedItems.count) / \(ClipboardStore.maxItems)")

                HStack {
                    Spacer()
                    if isConfirmingClear {
                        Button(loc("Vazgeç")) { isConfirmingClear = false }
                        Button(loc("Evet, Temizle"), role: .destructive) {
                            store.delete(store.unpinnedItems)
                            isConfirmingClear = false
                        }
                    } else {
                        Button(loc("Geçmişi Temizle…")) { isConfirmingClear = true }
                            .disabled(store.unpinnedItems.isEmpty)
                    }
                }
            } header: {
                Text(loc("Geçmiş"))
            } footer: {
                Text(loc("İğneli kartlar sayılmaz ve temizlenmez. Şifre yöneticilerinin gizli işaretlediği kopyalamalar hiç kaydedilmez."))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task {
            translationLanguages = await ClipboardTranslationView.loadTargetOptions()
        }
    }
}
