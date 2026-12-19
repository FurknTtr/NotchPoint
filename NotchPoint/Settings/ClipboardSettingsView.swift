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
            PanelSizeSection(tab: .clipboard)

            Section {
                Picker(loc("Çevrilecek dil"), selection: $settings.translationTargetLanguage) {
                    // Liste yüklenmeden de mevcut seçim görünsün.
                    if !translationLanguages.contains(where: { $0.minimalIdentifier == settings.translationTargetLanguage }) {
                        Text(ClipboardTranslationView.displayName(Locale.Language(identifier: settings.translationTargetLanguage)))
                            .tag(settings.translationTargetLanguage)
                    }
                    ForEach(translationLanguages, id: \.self) { language in
                        Text(ClipboardTranslationView.displayName(language))
                            .tag(language.minimalIdentifier)
                    }
                }
            } header: {
                Text(loc("Çeviri"))
            } footer: {
                Text(loc("Kartlara sağ tıklayıp \"Çevir\" deyince bu dile çevrilir; metin zaten bu dildeyse İngilizceye çevrilir. Çeviri ekranında dili anlık değiştirebilirsin. Çeviri tamamen cihazda yapılır; bir dil ilk kez kullanılırken macOS dil paketini indirmek için onay ister."))
                    .foregroundStyle(.secondary)
            }

            Section {
                Stepper(value: $settings.clipboardWordLimit, in: 10...2000, step: 10) {
                    LabeledContent(loc("Kelime sınırı"), value: loc("\(settings.clipboardWordLimit) kelime"))
                }
            } header: {
                Text(loc("Uzun metinler"))
            } footer: {
                Text(loc("Bu sınırı geçen metinler ayrıca dosya olarak da kaydedilir ve panelden sürüklenebilir: düz metin .txt, biçimli metin .rtf, görselli metin .rtfd. Görseller her zaman .png olarak kaydedilir."))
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
                Text(loc("İğneli kartlar bu sayıya girmez ve temizlenmez. Şifre yöneticilerinin gizli olarak işaretlediği kopyalamalar hiçbir zaman kaydedilmez."))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task {
            translationLanguages = await ClipboardTranslationView.loadTargetOptions()
        }
    }
}
