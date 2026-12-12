//
//  AIProvider.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Sağlayıcı ikonu.
/// - Claude: bilgisayarda kurulu Claude uygulamasının kendi ikonu (yoksa turuncu yıldız).
/// - Gemini: Gemini'nin dört köşeli yıldızı, kendi mavi-mor geçişiyle.
struct AIProviderIcon: View {
    let provider: AIProvider
    var size: CGFloat = 16

    var body: some View {
        switch provider {
        case .claude:
            if let icon = Self.claudeAppIcon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: size, height: size)
            } else {
                Image(systemName: "asterisk")
                    .font(.system(size: size * 0.8, weight: .bold))
                    .foregroundStyle(Color(red: 0.85, green: 0.47, blue: 0.34))
                    .frame(width: size, height: size)
            }
        case .gemini:
            Image(systemName: "sparkle")
                .font(.system(size: size * 0.9, weight: .regular))
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            Color(red: 0.29, green: 0.53, blue: 0.96),
                            Color(red: 0.61, green: 0.45, blue: 0.86),
                            Color(red: 0.85, green: 0.42, blue: 0.56),
                        ],
                        startPoint: .bottomLeading,
                        endPoint: .topTrailing
                    )
                )
                .frame(width: size, height: size)
        }
    }

    private static let claudeAppIcon: NSImage? = {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") else {
            return nil
        }
        return NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
    }()
}

nonisolated struct AIModelOption: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
}

/// AI sekmesindeki sağlayıcılar. Her biri bilgisayardaki resmi CLI'yı çalıştırır.
enum AIProvider: String, CaseIterable, Identifiable {
    case claude
    case gemini

    var id: String { rawValue }

    var title: String {
        switch self {
        case .claude: "Claude"
        case .gemini: "Gemini"
        }
    }

    /// Yönelme hâli (Türkçe ünlü uyumu): "Claude'a", "Gemini'ye".
    var titleDative: String {
        switch self {
        case .claude: loc("Claude'a")
        case .gemini: loc("Gemini'ye")
        }
    }

    var subtitle: String {
        switch self {
        case .claude: "Claude Code CLI"
        case .gemini: "Antigravity CLI"
        }
    }

    var symbol: String {
        switch self {
        case .claude: "sparkle"
        case .gemini: "diamond"
        }
    }

    /// CLI'nın yeri. Görünümler her çizimde sorduğu için bulunan yer saklanır; bulunamadıysa
    /// saklanmaz (sonradan kurulursa yakalansın).
    var executable: URL? {
        if let cached = Self.executableCache[self] { return cached }
        let found: URL? = switch self {
        case .claude: ClaudeCLI.locate()
        case .gemini: AntigravityCLI.locate()
        }
        if let found { Self.executableCache[self] = found }
        return found
    }

    private static var executableCache: [AIProvider: URL] = [:]

    /// Gemini'de düşünme seviyesi model adının içinde; ayrı seçici gösterilmez.
    var supportsEffort: Bool { self == .claude }

    /// Ayarlar'daki varsayılan model.
    var defaultModel: String {
        switch self {
        case .claude: AppSettings.shared.aiModel
        case .gemini: AppSettings.shared.aiGeminiModel
        }
    }

    /// Sohbet NotchPoint'ten düşünce (silindi veya 20 sınırını aştı) CLI'nın kendi kaydını da sil.
    func deleteSession(_ sessionID: String) async {
        switch self {
        case .claude: await ClaudeCLI.deleteSession(sessionID)
        case .gemini: await AntigravityCLI.deleteConversation(sessionID)
        }
    }

    /// Claude'da sabit liste; Gemini'de CLI'dan gelen, diske kaydedilen liste (ilk kez alınana kadar boş).
    var modelOptions: [AIModelOption] {
        switch self {
        case .claude: ClaudeCLI.models
        case .gemini: GeminiModelList.shared.options
        }
    }

    /// Liste ilk kez alınıyor mu (henüz gösterilecek bir şey yok).
    var isLoadingModels: Bool {
        self == .gemini && GeminiModelList.shared.options.isEmpty && GeminiModelList.shared.isRefreshing
    }

    func refreshModelsIfNeeded() {
        if self == .gemini { GeminiModelList.shared.refreshIfNeeded() }
    }

    func ask(
        _ prompt: String,
        model: String,
        effort: String,
        resumeSessionID: String?,
        workingDirectory: URL,
        hasAttachments: Bool,
        allowWeb: Bool
    ) -> AsyncThrowingStream<AIEvent, Error> {
        switch self {
        case .claude:
            ClaudeCLI.ask(
                prompt,
                model: model,
                effort: effort,
                resumeSessionID: resumeSessionID,
                workingDirectory: workingDirectory,
                allowFileReading: hasAttachments,
                allowWeb: allowWeb
            )
        case .gemini:
            // agy'de araçlar ayrı ayrı açılıp kapanmıyor; `allowWeb` şimdilik uygulanmıyor.
            AntigravityCLI.ask(prompt, model: model, resumeConversationID: resumeSessionID, workingDirectory: workingDirectory)
        }
    }
}
