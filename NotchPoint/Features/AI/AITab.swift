//
//  AITab.swift
//  NotchPoint
//

import AppKit
import SwiftUI

/// Hızlı soru: bilgisayardaki resmi AI CLI'ları ile (kullanıcının abonelikleri).
/// Solda sağlayıcı ikonları ve o sağlayıcının sohbet geçmişi; sağda sohbet. Model ve düşünme
/// seviyesi soru kutusunun üstünde. Cevap kelime kelime akar, her cevabın altında ilk kelime ve
/// toplam süre gösterilir. ⌥ Space ile her yerden açılır. Geçmiş sadece yerel diskte tutulur.
struct AITab: View {
    @Bindable private var chat = AIChat.shared
    @State private var input = ""
    @FocusState private var isInputFocused: Bool
    @State private var isDropTargeted = false
    @State private var dropWarning: String?

    var body: some View {
        HStack(spacing: 10) {
            sidebar
                .frame(width: 160)

            VStack(spacing: 6) {
                messageList
                attachmentChips
                composerOptions
                inputBar
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Dışarıdan veya NotchPoint'in içinden (Dosyalar, desk, Pano) dosya bırakılabilir.
            .dropDestination(for: URL.self) { urls, _ in
                let rejected = chat.addAttachments(urls.filter(\.isFileURL))
                showDropWarning(rejected: rejected)
                isInputFocused = true
                return true
            } isTargeted: { isDropTargeted = $0 }
            .overlay {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.55)))
                        .overlay(
                            Label(loc("Soruya eklemek için bırak"), systemImage: "paperclip")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(0.9))
                        )
                        .allowsHitTesting(false)
                }
            }
        }
        // ⌥ Space ile açılınca (ve sekme her açıldığında) soru kutusu hazır olsun.
        .task(id: chat.inputFocusRequest) {
            try? await Task.sleep(for: .milliseconds(80))
            isInputFocused = true
        }
        // Sağ tık › "AI'a sor" ile gelen metin soru kutusuna yazılır.
        .task(id: chat.draftRequest) {
            if let draft = chat.takeDraft() {
                input = draft
            }
        }
    }

    // MARK: - Sol: sağlayıcılar + geçmiş

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(AIProvider.allCases) { provider in
                    providerButton(provider)
                }
                Spacer(minLength: 0)
                Button {
                    chat.newChat()
                    input = ""
                    isInputFocused = true
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 30, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.06)))
                        .contentShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .help(loc("Yeni sohbet"))
            }

            Text(chat.provider.title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.4))
                .padding(.leading, 2)

            history
        }
        .foregroundStyle(.white.opacity(0.85))
    }

    /// Sağlayıcı ikonu; seçmek yeni sohbet başlatır (oturumlar sağlayıcıya özel).
    private func providerButton(_ provider: AIProvider) -> some View {
        let isSelected = chat.provider == provider
        let isAvailable = provider.executable != nil

        return Button {
            chat.select(provider)
        } label: {
            AIProviderIcon(provider: provider, size: 18)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(isSelected ? 0.18 : 0.04)))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(.white.opacity(isSelected ? 0.35 : 0), lineWidth: 1)
                )
                .opacity(isAvailable ? 1 : 0.35)
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(chat.isRunning)
        .help(isAvailable ? "\(provider.title) · \(provider.subtitle)" : loc("\(provider.title): CLI bulunamadı"))
    }

    private var history: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(chat.providerConversations) { conversation in
                    historyRow(conversation)
                }
            }
        }
        .scrollIndicators(.never)
        .overlay {
            if chat.providerConversations.isEmpty {
                Text(loc("Henüz sohbet yok"))
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.3))
            }
        }
    }

    private func historyRow(_ conversation: AIConversation) -> some View {
        let isCurrent = chat.currentConversationID == conversation.id

        return Button {
            chat.open(conversation)
            isInputFocused = true
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(conversation.title)
                    .font(.system(size: 11, weight: isCurrent ? .semibold : .regular))
                    .lineLimit(1)
                Text(conversation.updatedAt, format: .relative(presentation: .named))
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(isCurrent ? 0.14 : 0)))
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .disabled(chat.isRunning)
        .contextMenu {
            Button(loc("Sil"), role: .destructive) { chat.delete(conversation) }
        }
    }

    // MARK: - Sağ: ekler

    @ViewBuilder
    private var attachmentChips: some View {
        if !chat.pendingAttachments.isEmpty || dropWarning != nil {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(chat.pendingAttachments, id: \.self) { url in
                        HStack(spacing: 5) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false)))
                                .resizable()
                                .frame(width: 14, height: 14)
                            Text(url.lastPathComponent)
                                .font(.system(size: 10))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: 140)
                            Button {
                                chat.removeAttachment(url)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                            .buttonStyle(.plain)
                            .help(loc("Kaldır"))
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Capsule().fill(.white.opacity(0.1)))
                    }

                    if let dropWarning {
                        Text(dropWarning)
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                    }
                }
            }
            .scrollIndicators(.never)
            .foregroundStyle(.white.opacity(0.85))
        }
    }

    private func showDropWarning(rejected: Int) {
        guard rejected > 0 else { return }
        dropWarning = loc("\(rejected) dosya eklenmedi (klasör, 30 MB'tan büyük ya da en fazla 5 dosya)")
        Task {
            try? await Task.sleep(for: .seconds(4))
            dropWarning = nil
        }
    }

    // MARK: - Sağ: model ve düşünme (soru kutusunun üstünde)

    private var composerOptions: some View {
        HStack(spacing: 6) {
            chipMenu(
                value: chat.provider.isLoadingModels ? loc("Yükleniyor…") : chat.modelTitle,
                symbol: "cpu",
                options: chat.modelOptions.map { ($0.id, $0.title) },
                selection: $chat.model
            )
            if chat.provider.supportsEffort {
                chipMenu(
                    value: chat.effort,
                    symbol: "brain",
                    options: ClaudeCLI.effortLevels.map { ($0, $0) },
                    selection: $chat.effort
                )
            }
            Spacer()
        }
    }

    private func chipMenu(value: String, symbol: String, options: [(String, String)], selection: Binding<String>) -> some View {
        Menu {
            ForEach(options, id: \.0) { id, label in
                Button(label) { selection.wrappedValue = id }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 9))
                Text(value).font(.system(size: 10, weight: .medium))
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .semibold))
            }
            .foregroundStyle(.white.opacity(0.75))
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Capsule().fill(.white.opacity(0.08)))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(chat.isRunning)
    }

    // MARK: - Sağ: mesajlar

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if chat.messages.isEmpty {
                    VStack(spacing: 8) {
                        AIProviderIcon(provider: chat.provider, size: 28)
                        Text(loc("\(chat.provider.titleDative) hızlı bir soru sor · ⌥ Space"))
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .frame(maxWidth: .infinity, minHeight: 150)
                } else {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(chat.messages) { message in
                            AIMessageView(message: message)
                                .id(message.id)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .scrollIndicators(.never)
            .onChange(of: chat.messages.last?.text) {
                if let last = chat.messages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }

    // MARK: - Sağ: giriş

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 6) {
            TextField(loc("\(chat.provider.titleDative) sor…"), text: $input, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .lineLimit(1...4)
                .focused($isInputFocused)
                .onSubmit(send)
                // Kutu boşken ↑: sekme çubuğuna çık (doluyken ↑ yazının içinde imleci taşır).
                .onKeyPress(.upArrow) {
                    guard input.isEmpty else { return .ignored }
                    NotchKeyboard.shared.focusTabBar()
                    return .handled
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.1)))

            Button {
                if chat.isRunning { chat.stop() } else { send() }
            } label: {
                Image(systemName: chat.isRunning ? "stop.fill" : "arrow.up")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(.white.opacity(chat.isRunning || !input.isEmpty || !chat.pendingAttachments.isEmpty ? 0.9 : 0.3)))
            }
            .buttonStyle(.plain)
            .help(chat.isRunning ? loc("Durdur") : loc("Gönder"))
        }
    }

    private func send() {
        guard !chat.isRunning else { return }
        chat.send(input)
        input = ""
        isInputFocused = true
    }
}

/// Tek mesaj: soru sağda, cevap solda; cevabın altında süreler ve kopyala.
private struct AIMessageView: View {
    let message: AIChat.Message
    @State private var didCopy = false

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 40)
                VStack(alignment: .trailing, spacing: 4) {
                    if let names = message.attachmentNames, !names.isEmpty {
                        ForEach(names, id: \.self) { name in
                            Label(name, systemImage: "paperclip")
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.6))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    Text(message.text)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.95))
                        .textSelection(.enabled)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.14)))
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 5) {
                if message.text.isEmpty {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text(message.status ?? (message.isThinking ? loc("Düşünüyor…") : loc("Bekleniyor…")))
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                } else {
                    Text(Self.markdown(message.text))
                        .font(.system(size: 12))
                        .foregroundStyle(message.isError ? .orange : .white.opacity(0.92))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                footer
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if message.totalSeconds != nil || message.firstTokenSeconds != nil {
            HStack(spacing: 8) {
                Text(timingText)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.35))

                if message.totalSeconds != nil, !message.isError {
                    Button {
                        let pasteboard = NSPasteboard.general
                        pasteboard.clearContents()
                        pasteboard.setString(message.text, forType: .string)
                        didCopy = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.2))
                            didCopy = false
                        }
                    } label: {
                        Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9))
                            .foregroundStyle(didCopy ? .green : .white.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                    .help(loc("Cevabı kopyala"))
                }
            }
        }
    }

    /// Ör. "Sonnet · medium · ilk kelime 1,8 sn · toplam 4,2 sn"
    private var timingText: String {
        var parts: [String] = []
        if let modelTitle = message.modelTitle { parts.append(modelTitle) }
        if let effort = message.effort { parts.append(effort) }
        if let first = message.firstTokenSeconds { parts.append(loc("ilk kelime \(first.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.current.locale))) sn")) }
        if let total = message.totalSeconds { parts.append(loc("toplam \(total.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.current.locale))) sn")) }
        return parts.joined(separator: " · ")
    }

    /// Kalın, italik, satır içi kod ve linkler işlenir; satır yapısı korunur.
    private static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }
}
