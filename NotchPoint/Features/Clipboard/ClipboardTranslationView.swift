//
//  ClipboardTranslationView.swift
//  NotchPoint
//

import NaturalLanguage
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

    private let store = ClipboardStore.shared
    private static let holdReason = "clipboard-translation"

    private enum Status: Equatable {
        case loading, recognizing, translating, done, noText
        case failed(String)
    }

    @State private var sourceText = ""
    @State private var translatedText = ""
    @State private var status: Status = .loading
    @State private var sourceLanguage: Locale.Language?
    @State private var targetLanguage: Locale.Language?
    /// Kullanıcı menüden hedef dil seçtiyse otomatik kural uygulanmaz.
    @State private var isTargetPinned = false
    @State private var configuration: TranslationSession.Configuration?
    @State private var targetOptions: [Locale.Language] = []
    /// Son çeviriye gönderilen metin (aynı metin için tekrar çeviri başlatılmasın).
    @State private var lastRequestedText = ""
    @State private var editDebounce: Task<Void, Never>?
    @State private var didCopyTranslation = false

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
        .task { await loadSource() }
        .task { targetOptions = await Self.loadTargetOptions() }
        .translationTask(configuration) { session in
            await translate(using: session)
        }
        .onDisappear {
            editDebounce?.cancel()
            PanelHold.release(Self.holdReason)
        }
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
                Text(sourceLanguage.map(Self.displayName) ?? loc("Algılanıyor"))
                    .foregroundStyle(.white.opacity(0.6))
                Image(systemName: "arrow.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.4))
                targetMenu
            }
            .font(.system(size: 11))

            Button {
                copyTranslation()
            } label: {
                Label(didCopyTranslation ? loc("Kopyalandı") : loc("Kopyala"), systemImage: didCopyTranslation ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(didCopyTranslation ? .green : .white.opacity(0.8))
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(Capsule().fill(.white.opacity(0.08)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(status != .done)
            .opacity(status == .done ? 1 : 0.4)
        }
        .foregroundStyle(.white.opacity(0.85))
        .frame(height: 22)
    }

    private var targetMenu: some View {
        Menu {
            ForEach(targetOptions, id: \.self) { language in
                Button(Self.displayName(language)) {
                    targetLanguage = language
                    isTargetPinned = true
                    startTranslation(force: true)
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(targetLanguage.map(Self.displayName) ?? loc("Hedef"))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
            }
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(Capsule().fill(.white.opacity(0.1)))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    // MARK: - Sol: orijinal

    private var sourcePane: some View {
        VStack(alignment: .leading, spacing: 6) {
            paneTitle(isImage ? loc("Görseldeki metin · düzenlenebilir") : loc("Orijinal"))

            if isImage {
                HStack(alignment: .top, spacing: 8) {
                    if let url = store.exportURL(for: item) {
                        ClipboardThumbnail(url: url, contentMode: .fit)
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    imageTextEditor
                }
            } else {
                ScrollView {
                    Text(sourceText)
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
        if status == .recognizing {
            progress(loc("Görseldeki metin okunuyor…"))
        } else if status == .noText, sourceText.isEmpty {
            message(loc("Bu görselde metin bulunamadı."))
        } else {
            TextEditor(text: $sourceText)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.9))
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.06)))
                .onChange(of: sourceText) { scheduleRetranslation() }
        }
    }

    // MARK: - Sağ: çeviri

    private var translationPane: some View {
        VStack(alignment: .leading, spacing: 6) {
            paneTitle(loc("Çeviri"))

            switch status {
            case .loading, .recognizing:
                progress(nil)
            case .translating:
                if translatedText.isEmpty {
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
            Text(translatedText)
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

    // MARK: - Akış

    private func loadSource() async {
        if isImage {
            status = .recognizing
            guard let url = store.exportURL(for: item),
                  let text = await TextRecognizer.recognizeText(in: url)
            else {
                status = .noText
                return
            }
            sourceText = text
        } else {
            sourceText = store.fullText(for: item) ?? ""
        }
        startTranslation()
    }

    /// Görsel metni düzenlenince: yazmayı bitirmesini bekle, sonra yeniden çevir.
    private func scheduleRetranslation() {
        guard sourceText != lastRequestedText else { return }
        editDebounce?.cancel()
        editDebounce = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            startTranslation()
        }
    }

    private func startTranslation(force: Bool = false) {
        let text = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            translatedText = ""
            status = .noText
            return
        }
        guard force || text != lastRequestedText else { return }
        lastRequestedText = sourceText

        let detected = Self.detectLanguage(of: text)
        sourceLanguage = detected
        if !isTargetPinned {
            targetLanguage = Self.defaultTarget(for: detected)
        }

        status = .translating
        PanelHold.hold(Self.holdReason)

        // Aynı dil çifti: yeni metinle yeniden çalıştır. Farklı çift: yeni oturum.
        if let current = configuration, current.source == detected, current.target == targetLanguage {
            configuration?.invalidate()
        } else {
            configuration = TranslationSession.Configuration(source: detected, target: targetLanguage)
        }
    }

    private func translate(using session: TranslationSession) async {
        let text = lastRequestedText
        do {
            let response = try await session.translate(text)
            // Bu arada metin değiştiyse eski sonucu yazma.
            guard text == lastRequestedText else { return }
            translatedText = response.targetText
            status = .done
        } catch {
            status = .failed(loc("Çeviri yapılamadı. Dil paketi indirilmemiş olabilir ya da bu dil çifti desteklenmiyor olabilir."))
        }
        PanelHold.release(Self.holdReason)
    }

    private func copyTranslation() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(translatedText, forType: .string)
        ClipboardMonitor.shared.noteOwnCopy()
        withAnimation(.easeOut(duration: 0.15)) { didCopyTranslation = true }
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation(.easeOut(duration: 0.2)) { didCopyTranslation = false }
        }
    }

    // MARK: - Dil yardımcıları

    /// Kaynak dili cihazda algılar (NaturalLanguage). Emin olunamazsa `nil`; çeviri sistemi kendisi dener.
    private static func detectLanguage(of text: String) -> Locale.Language? {
        guard let language = NLLanguageRecognizer.dominantLanguage(for: text) else { return nil }
        return Locale.Language(identifier: language.rawValue)
    }

    /// Ayarlardaki hedef dil; metin zaten o dildeyse İngilizce (hedef İngilizceyse Türkçe).
    private static func defaultTarget(for source: Locale.Language?) -> Locale.Language {
        let preferred = Locale.Language(identifier: AppSettings.shared.translationTargetLanguage)
        guard let source, source.languageCode == preferred.languageCode else { return preferred }
        return Locale.Language(identifier: preferred.languageCode?.identifier == "en" ? "tr" : "en")
    }

    static func loadTargetOptions() async -> [Locale.Language] {
        let languages = await LanguageAvailability().supportedLanguages
        var seen = Set<String>()
        return languages
            .filter { seen.insert($0.minimalIdentifier).inserted }
            .sorted { displayName($0).localizedCompare(displayName($1)) == .orderedAscending }
    }

    nonisolated static func displayName(_ language: Locale.Language) -> String {
        AppLanguage.current.locale.localizedString(forIdentifier: language.minimalIdentifier) ?? language.minimalIdentifier
    }
}
