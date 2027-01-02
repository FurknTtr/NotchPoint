//
//  Translator.swift
//  NotchPoint
//

import NaturalLanguage
import SwiftUI
import Translation

/// Bir metnin çevirisi: kaynak, hedef dil ve sonuç. Pano'nun çeviri ekranı ve araç hapı kullanır.
///
/// Çeviri tamamen cihazda yapılır (Apple Translation). Oturumu yalnızca bir görünüm açabildiği için görünüm
/// `.translationTask(translator.configuration) { await translator.translate(using: $0) }` ile bağlanır.
@Observable
final class Translator {
    enum Status: Equatable {
        case loading, recognizing, translating, done, noText
        case failed(String)
    }

    var sourceText = ""
    private(set) var translatedText = ""
    private(set) var status: Status = .loading
    private(set) var sourceLanguage: Locale.Language?
    private(set) var targetLanguage: Locale.Language?
    private(set) var configuration: TranslationSession.Configuration?
    private(set) var didCopy = false

    /// Kullanıcı menüden hedef dil seçtiyse otomatik kural uygulanmaz.
    @ObservationIgnored private var isTargetPinned = false
    /// Son çeviriye gönderilen metin (aynı metin için tekrar çeviri başlatılmasın).
    @ObservationIgnored private var lastRequestedText = ""
    @ObservationIgnored private var editDebounce: Task<Void, Never>?
    @ObservationIgnored private var warmUpTask: Task<Void, Never>?
    /// Bu çalışmada en son çevrilen metnin dili; modeli ısıtırken kullanılır.
    private static var lastSource: Locale.Language?
    /// Çeviri sürerken panel bu sebeple açık tutulur (`PanelHold`); `nil`: panel tutulmaz.
    @ObservationIgnored private let holdReason: String?

    init(holdReason: String? = nil) {
        self.holdReason = holdReason
    }

    // MARK: - Akış

    /// Kopyalanan öğenin metnini getirip çevirir; görselde önce içindeki yazı cihazda çıkarılır (Vision).
    func load(_ item: ClipboardItem) async {
        let store = ClipboardStore.shared
        if item.kind == .image {
            let url = store.exportURL(for: item)
            await load { if let url { await TextRecognizer.recognizeText(in: url) } else { nil } }
        } else {
            sourceText = store.fullText(for: item) ?? ""
            start()
        }
    }

    /// Görseldeki yazıyı çıkarıp çevirir.
    func load(imageData: Data) async {
        await load { await TextRecognizer.recognizeText(in: imageData) }
    }

    private func load(_ recognize: () async -> String?) async {
        // Görselden önce yazılan metin için bekleyen çeviri araya girmesin.
        editDebounce?.cancel()
        status = .recognizing
        let text = await recognize()
        guard !Task.isCancelled else { return }
        guard let text else {
            status = .noText
            return
        }
        sourceText = text
        start()
    }

    /// Metin düzenlenince: yazmayı bitirmesini bekle, sonra yeniden çevir.
    func scheduleRetranslation() {
        guard sourceText != lastRequestedText else { return }
        editDebounce?.cancel()
        editDebounce = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            start()
        }
    }

    func pickTarget(_ language: Locale.Language) {
        targetLanguage = language
        isTargetPinned = true
        start(force: true)
    }

    func start(force: Bool = false) {
        let text = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            lastRequestedText = ""
            translatedText = ""
            targetLanguage = targetLanguage ?? Self.defaultTarget(for: nil)
            status = .noText
            releaseHold()
            return
        }
        guard force || text != lastRequestedText else { return }
        lastRequestedText = sourceText

        let detected = Self.detectLanguage(of: text)
        sourceLanguage = detected
        Self.lastSource = detected ?? Self.lastSource
        if !isTargetPinned {
            targetLanguage = Self.defaultTarget(for: detected)
        }

        status = .translating
        if let holdReason { PanelHold.hold(holdReason) }

        // Aynı dil çifti: yeni metinle yeniden çalıştır. Farklı çift: yeni oturum.
        if let current = configuration, current.source == detected, current.target == targetLanguage {
            configuration?.invalidate()
        } else {
            configuration = TranslationSession.Configuration(source: detected, target: targetLanguage)
        }
    }

    func translate(using session: TranslationSession) async {
        let text = lastRequestedText
        // Görünüm yeniden gelince eski oturum kendiliğinden çalışır; kutu o arada boşaltılmış olabilir.
        guard !text.isEmpty else { return }
        do {
            let response = try await session.translate(text)
            // Bu arada metin değiştiyse eski sonucu yazma.
            guard text == lastRequestedText else { return }
            translatedText = response.targetText
            status = .done
        } catch {
            // Yerine yenisi başladıysa hata değil.
            guard !Task.isCancelled, text == lastRequestedText else { return }
            status = .failed(loc("Çeviri yapılamadı. Dil paketi indirilmemiş olabilir ya da bu dil çifti desteklenmiyor olabilir."))
        }
        releaseHold()
    }

    /// macOS çeviri modelini birkaç saniye boşta kalınca bırakıyor, sonraki çeviri onu yeniden yüklerken bekliyor
    /// (ölçüldü: 1,1–1,9 sn, çok beklemişse 2,5–5 sn; yüklüyken ~0,7). Kişi daha yazmadan kısa bir deneme çevirisi onu
    /// yükletir. Oturumu açık tutmak ya da `prepareTranslation` yetmiyor.
    func warmUp() {
        // Öncesinde oturumu yalnızca bir görünüm açabiliyor.
        guard #available(macOS 26.0, *) else { return }
        let target = targetLanguage ?? Self.defaultTarget(for: nil)
        var source = Self.lastSource ?? Locale.Language(identifier: "en")
        if source.languageCode == target.languageCode { source = Self.defaultTarget(for: target) }
        warmUpTask = Task {
            // Paket kurulu değilse dokunma: macOS indirme onayı sormasın.
            guard await LanguageAvailability().status(from: source, to: target) == .installed, !Task.isCancelled else { return }
            _ = try? await TranslationSession(installedSource: source, target: target).translate("Hi")
        }
    }

    /// Görünüm kapanınca.
    func stop() {
        editDebounce?.cancel()
        warmUpTask?.cancel()
        releaseHold()
    }

    private func releaseHold() {
        if let holdReason { PanelHold.release(holdReason) }
    }

    func copyTranslation() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(translatedText, forType: .string)
        ClipboardMonitor.shared.noteOwnCopy()
        withAnimation(.easeOut(duration: 0.15)) { didCopy = true }
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation(.easeOut(duration: 0.2)) { didCopy = false }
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

/// Hedef dil menüsü: seçili dilin adı ve ok.
struct TranslationTargetMenu: View {
    let translator: Translator
    /// Araç hapındaki küçük hâli: uzun dil adı kısalır, tıklanan yer görünenden yüksektir.
    var isCompact = false

    @State private var options: [Locale.Language] = []

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { language in
                Button(Translator.displayName(language)) { translator.pickTarget(language) }
            }
        } label: {
            HStack(spacing: 3) {
                Text(title)
                    .lineLimit(1)
                    .frame(width: isCompact ? min(Self.width(of: title), 130) : nil)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
            }
            .padding(.horizontal, 7)
            .frame(height: isCompact ? 17 : 20)
            .background(Capsule().fill(.white.opacity(0.1)))
            .frame(height: isCompact ? 26 : 20)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .task { options = await Translator.loadTargetOptions() }
    }

    private var title: String { translator.targetLanguage.map(Translator.displayName) ?? loc("Hedef") }

    private static func width(of title: String) -> CGFloat {
        ceil((title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width) + 1
    }
}

/// Çeviriyi panoya kopyalayan düğme; basınca kısa süre "Kopyalandı" yazar.
struct CopyTranslationButton: View {
    let translator: Translator

    var body: some View {
        Button {
            translator.copyTranslation()
        } label: {
            Label(translator.didCopy ? loc("Kopyalandı") : loc("Kopyala"), systemImage: translator.didCopy ? "checkmark" : "doc.on.doc")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(translator.didCopy ? .green : .white.opacity(0.8))
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(Capsule().fill(.white.opacity(0.08)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(translator.status != .done)
        .opacity(translator.status == .done ? 1 : 0.4)
    }
}
