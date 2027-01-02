//
//  ClipboardTranslationView.swift
//  NotchPoint
//

import SwiftUI
import Translation

/// Kartın çeviri ekranı: solda orijinal (metin ya da görsel + içindeki yazı), sağda çeviri.
///
/// - Metin kartı: metin doğrudan çevrilir.
/// - Görsel kartı: önce içindeki yazı cihazda çıkarılır (Vision). Çıkarılan yazı düzenlenebilir;
///   düzeltme yapınca çeviri kısa bir beklemeden sonra kendiliğinden yenilenir.
///
/// Çeviri tamamen cihazda yapılır (Apple Translation). Bir dil çifti ilk kez kullanılırken macOS
/// dil paketini indirmek için onay ister; bu sürede panel açık tutulur (`PanelHold`).
struct ClipboardTranslationView: View {
    let item: ClipboardItem
    let onClose: () -> Void

    @State private var translator = Translator(holdReason: "clipboard-translation")

    private var isImage: Bool { item.kind == .image }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header

            HStack(spacing: 8) {
                sourcePane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                translationPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { await translator.load(item) }
        .translationTask(translator.configuration) { session in
            await translator.translate(using: session)
        }
        .onDisappear { translator.stop() }
    }

    // MARK: - Başlık

    private var header: some View {
        HStack(spacing: 8) {
            Button(action: onClose) {
                Label(loc("Geri"), systemImage: "chevron.left")
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(Capsule().fill(.white.opacity(0.08)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            Text(loc("Çeviri"))
                .font(.system(size: 12, weight: .semibold))

            Spacer()

            HStack(spacing: 5) {
                Text(translator.sourceLanguage.map(Translator.displayName) ?? loc("Algılanıyor"))
                    .foregroundStyle(.white.opacity(0.6))
                Image(systemName: "arrow.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.4))
                TranslationTargetMenu(translator: translator)
            }
            .font(.system(size: 11))

            CopyTranslationButton(translator: translator)
        }
        .foregroundStyle(.white.opacity(0.85))
        .frame(height: 22)
    }

    // MARK: - Sol: orijinal

    private var sourcePane: some View {
        VStack(alignment: .leading, spacing: 6) {
            paneTitle(isImage ? loc("Görseldeki metin · düzenlenebilir") : loc("Orijinal"))

            if isImage {
                HStack(alignment: .top, spacing: 8) {
                    if let url = ClipboardStore.shared.exportURL(for: item) {
                        ClipboardThumbnail(url: url, contentMode: .fit)
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    imageTextEditor
                }
            } else {
                ScrollView {
                    Text(translator.sourceText)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.9))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.05)))
    }

    @ViewBuilder
    private var imageTextEditor: some View {
        if translator.status == .recognizing {
            progress(loc("Görseldeki metin okunuyor…"))
        } else if translator.status == .noText, translator.sourceText.isEmpty {
            message(loc("Bu görselde metin bulunamadı."))
        } else {
            TextEditor(text: $translator.sourceText)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.9))
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.06)))
                .onChange(of: translator.sourceText) { translator.scheduleRetranslation() }
        }
    }

    // MARK: - Sağ: çeviri

    private var translationPane: some View {
        VStack(alignment: .leading, spacing: 6) {
            paneTitle(loc("Çeviri"))

            switch translator.status {
            case .loading, .recognizing:
                progress(nil)
            case .translating:
                if translator.translatedText.isEmpty {
                    progress(loc("Çevriliyor… İlk kullanımda macOS dil paketini indirmek için onay isteyebilir."))
                } else {
                    translatedTextView.opacity(0.5)
                }
            case .done:
                translatedTextView
            case .noText:
                message(loc("Çevrilecek metin yok."))
            case .failed(let text):
                message(text, color: .orange)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.05)))
    }

    private var translatedTextView: some View {
        ScrollView {
            Text(translator.translatedText)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.95))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.never)
    }

    // MARK: - Küçük parçalar

    private func paneTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white.opacity(0.45))
    }

    private func progress(_ text: String?) -> some View {
        VStack(spacing: 6) {
            ProgressView().controlSize(.small)
            if let text {
                Text(text)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func message(_ text: String, color: Color = .white.opacity(0.5)) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(color)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
