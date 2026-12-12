//
//  AISettingsView.swift
//  NotchPoint
//

import SwiftUI

struct AISettingsView: View {
    @Bindable private var settings = AppSettings.shared
    private var geminiModels: [AIModelOption] { GeminiModelList.shared.options }

    var body: some View {
        Form {
            PanelSizeSection(tab: .ai)

            Section {
                Picker(loc("Açılışta"), selection: $settings.aiProvider) {
                    ForEach(AIProvider.allCases) { provider in
                        Text(provider.title).tag(provider.rawValue)
                    }
                }
            } header: {
                Text(loc("Sağlayıcı"))
            } footer: {
                Text(loc("AI sekmesine her yerden ⌥ Space ile ulaşabilirsin."))
                    .foregroundStyle(.secondary)
            }

            Section {
                cliRow(.claude)

                Picker(loc("Varsayılan model"), selection: $settings.aiModel) {
                    ForEach(ClaudeCLI.models) { model in
                        Text(model.title).tag(model.id)
                    }
                }

                Picker(loc("Varsayılan düşünme"), selection: $settings.aiEffort) {
                    ForEach(ClaudeCLI.effortLevels, id: \.self) { level in
                        Text(level).tag(level)
                    }
                }
            } header: {
                Text("Claude")
            } footer: {
                Text(loc("Resmi Claude Code komutuyla (claude -p) çalışır ve aboneliğini kullanır. Dosya ve komut araçları kapalıdır, sadece soru-cevap yapar."))
                    .foregroundStyle(.secondary)
            }

            Section {
                cliRow(.gemini)

                Picker(loc("Varsayılan model"), selection: $settings.aiGeminiModel) {
                    if !geminiModels.contains(where: { $0.id == settings.aiGeminiModel }) {
                        Text(settings.aiGeminiModel).tag(settings.aiGeminiModel)
                    }
                    ForEach(geminiModels) { model in
                        Text(model.title).tag(model.id)
                    }
                }
            } header: {
                Text("Gemini")
            } footer: {
                Text(loc("Google Antigravity CLI'sı (agy) ile çalışır. Düşünme seviyesi model adının içindedir. Bu CLI'nın araçları tamamen kapatılamıyor; kısıtlı ortamda ve boş bir klasörde çalıştırılır. Claude'a göre daha yavaş başlar ve soru başına daha çok token harcar."))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { GeminiModelList.shared.refreshIfNeeded() }
    }

    private func cliRow(_ provider: AIProvider) -> some View {
        LabeledContent("CLI") {
            if let url = provider.executable {
                Text(url.path(percentEncoded: false))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text(loc("Bulunamadı")).foregroundStyle(.orange)
            }
        }
    }
}
