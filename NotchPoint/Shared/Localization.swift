//
//  Localization.swift
//  NotchPoint
//

import SwiftUI
import Synchronization

/// Uygulamanın dili. Ayarlar › Genel'den seçilir; seçilmediyse sistemin dili (Türkçe değilse İngilizce).
///
/// Kodda metinler Türkçe yazılır ve `loc("…")` ile sarılır; İngilizceleri `Localizable.xcstrings`'te
/// aynı Türkçe metnin karşısında durur. Çevirisi olmayan metin Türkçe görünür.
nonisolated enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case english = "en"
    case turkish = "tr"

    var id: String { rawValue }

    /// Her dil kendi adıyla (yanlış dilde kalan kullanıcı da bulabilsin).
    var title: String {
        switch self {
        case .english: "English"
        case .turkish: "Türkçe"
        }
    }

    static var system: AppLanguage {
        Locale.preferredLanguages.first?.hasPrefix("tr") == true ? .turkish : .english
    }

    /// Arka plandaki kod da (ör. pano işleme) çeviri istediği için kilitli; `AppSettings` yazar.
    static var current: AppLanguage {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }

    private static let storage = Mutex(AppLanguage.system)

    /// Tarih ve sayılar için: dil uygulamanınki, bölge (saat biçimi vb.) sisteminki.
    var locale: Locale {
        var components = Locale.Components(locale: .current)
        components.languageComponents = .init(identifier: rawValue)
        components.languageComponents.region = Locale.current.region
        return Locale(components: components)
    }

    fileprivate static let englishBundle = Bundle.main.url(forResource: "en", withExtension: "lproj").flatMap(Bundle.init(url:))
}

/// Metnin uygulama dilindeki hâli. Sistem dilinden bağımsızdır: seçilen dilin tablosuna doğrudan bakar.
nonisolated func loc(_ text: String.LocalizationValue) -> String {
    let language = AppLanguage.current
    guard language == .english, let bundle = AppLanguage.englishBundle else {
        // Türkçe metin anahtarın kendisi: olmayan bir tabloya bakınca anahtar aynen döner.
        return String(localized: text, table: "None", locale: language.locale)
    }
    return String(localized: text, bundle: bundle, locale: language.locale)
}

extension View {
    /// Pencere köklerine konur: dil değişince içerik baştan kurulur, bütün metinler yenilenir.
    /// Görünümün `body`'sinin içine değil dışına konmalı: `body`'de hesaplanmış metinler (ör. Ayarlar'ın
    /// sekme adları) içeriden yenilenmiyor, eski dilde kalıyordu.
    func localizedRoot() -> some View {
        modifier(LocalizedRoot())
    }
}

private struct LocalizedRoot: ViewModifier {
    func body(content: Content) -> some View {
        let language = AppSettings.shared.language
        content
            .environment(\.locale, language.locale)
            .id(language)
    }
}
