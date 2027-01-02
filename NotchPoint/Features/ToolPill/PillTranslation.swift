//
//  PillTranslation.swift
//  NotchPoint
//

import SwiftUI
import Translation

/// Haptaki çeviri: kutu boş gelir, kişi yazar ya da yapıştırır. Yapıştırılan görselin içindeki yazı çevrilir.
@Observable
final class PillTranslation {
    let translator = Translator()
    /// Yapıştırılan görsel; kutudaki yazı ondan geldikçe küçüğü gösterilir.
    private(set) var image: NSImage?
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init() {
        // Boş kutu: hedef dil baştan görünsün.
        translator.start()
    }

    func paste(imageData: Data) {
        loadTask?.cancel()
        image = NSImage(data: imageData)
        loadTask = Task {
            await translator.load(imageData: imageData)
            guard !Task.isCancelled, translator.status == .noText else { return }
            // Görselde yazı yok: kutudaki eski yazı da onun yerine kalmasın.
            translator.sourceText = ""
            translator.start()
        }
    }

    func textChanged() {
        // Yazı silindi ya da yazısı okunamayan görselin yerine elle yazılıyor: görselle ilgisi kalmadı.
        if translator.status != .recognizing, translator.sourceText.isEmpty || translator.status == .noText { image = nil }
        translator.scheduleRetranslation()
    }

    func stop() {
        loadTask?.cancel()
        translator.stop()
    }

    var sourceName: String {
        if translator.status == .noText { return loc("Otomatik") }
        return translator.sourceLanguage.map(Translator.displayName) ?? loc("Algılanıyor")
    }
}

struct PillTranslationView: View {
    let model: PillTranslation
    /// Üst sırada geri oku ve simgenin kapladığı yer.
    let barLeading: CGFloat

    private var translator: Translator { model.translator }

    var body: some View {
        VStack(spacing: 0) {
            languages
                .padding(.leading, barLeading - 9)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .frame(height: ToolPillModel.barHeight)
                .padding(.bottom, 3)
            source
                .padding(.bottom, 6)
            translation
        }
        .padding(.horizontal, 9)
        .padding(.bottom, 9)
        .onAppear { translator.warmUp() }
        .translationTask(translator.configuration) { session in
            await translator.translate(using: session)
        }
    }

    private var languages: some View {
        HStack(spacing: 4) {
            Text(model.sourceName)
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
            Image(systemName: "arrow.right")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(.white.opacity(0.4))
            TranslationTargetMenu(translator: translator, isCompact: true)
        }
        .font(.system(size: 11))
        .foregroundStyle(.white.opacity(0.85))
    }

    private var source: some View {
        @Bindable var translator = translator
        return HStack(alignment: .top, spacing: 8) {
            if let image = model.image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            if translator.status == .recognizing {
                progress(loc("Görseldeki metin okunuyor…"))
            } else {
                PasteTextView(text: $translator.sourceText, onPasteText: { translator.start() }, onPasteImage: model.paste(imageData:))
                    .overlay(alignment: .topLeading) {
                        if translator.sourceText.isEmpty {
                            Text(model.image == nil ? loc("Yaz ya da yapıştır") : loc("Bu görselde metin bulunamadı."))
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.4))
                                .allowsHitTesting(false)
                        }
                    }
                    .onChange(of: translator.sourceText) { model.textChanged() }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(height: 72)
        .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.08)))
    }

    private var translation: some View {
        HStack(alignment: .bottom, spacing: 0) {
            Group {
                switch translator.status {
                case .loading, .recognizing, .noText:
                    Color.clear
                case .translating where translator.translatedText.isEmpty:
                    progress(nil)
                case .translating:
                    result.opacity(0.5)
                case .done:
                    result
                case .failed(let text):
                    Text(text)
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.leading, 10)
            .padding(.vertical, 7)
            copyButton
        }
        .frame(height: 80)
        .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.05)))
    }

    /// Yazının yanında kendi sütununda, sağ altta durur; üstünü kapatmaz.
    private var copyButton: some View {
        PillButton(symbol: translator.didCopy ? "checkmark" : "doc.on.doc", title: translator.didCopy ? loc("Kopyalandı") : loc("Kopyala"),
                   width: 30, height: 30, iconSize: 12) { translator.copyTranslation() }
            .disabled(translator.status != .done)
            .opacity(translator.status == .done ? 1 : 0.35)
    }

    private var result: some View {
        ScrollView {
            Text(translator.translatedText)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.95))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.never)
    }

    private func progress(_ text: String?) -> some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            if let text {
                Text(text)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
