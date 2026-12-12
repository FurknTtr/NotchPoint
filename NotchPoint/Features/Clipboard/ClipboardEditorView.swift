//
//  ClipboardEditorView.swift
//  NotchPoint
//

import SwiftUI

/// Düzenleme penceresinin içeriği.
///
/// - Düz metin: düz olarak düzenlenir.
/// - Biçimli metin: kalın, italik, liste gibi biçimlendirmeler korunur.
/// - Görselli metin: sadece yazı düzenlenir; görseller kilitli (silinemez, değiştirilemez).
struct ClipboardEditorView: View {
    let session: ClipboardEditSession
    /// "Vazgeç": pencereyi kapatmayı dener (kaydedilmemiş değişiklik varsa sorar).
    let onCancel: () -> Void
    /// Kaydettikten sonra pencereyi kapatır.
    let onSaved: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if session.hasLockedImages {
                    Label(loc("Görseller kilitli, sadece yazı düzenlenir"), systemImage: "lock")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if session.document.isDirty {
                    Text(loc("Kaydedilmedi"))
                        .font(.callout)
                        .foregroundStyle(.orange)
                }

                Button(loc("Vazgeç"), action: onCancel)
                    .keyboardShortcut(.cancelAction)

                Button {
                    Task {
                        await session.save()
                        onSaved()
                    }
                } label: {
                    Label(loc("Kaydet ve Kopyala"), systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!session.document.isDirty || session.isSaving)
                .help(loc("Kartın üzerine yazar ve düzenlenmiş hâlini panoya kopyalar"))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            // Notlar gibi: pencerenin tamamı tek bir sayfa, zemin temayı izler.
            RichTextEditor(document: session.document)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .frame(minWidth: 420, minHeight: 300)
    }
}
