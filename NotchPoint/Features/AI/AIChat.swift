//
//  AIChat.swift
//  NotchPoint
//

import Foundation

/// Tek bir sohbetin kaydı. Sadece yerel diskte tutulur (web ile senkronize olmaz).
nonisolated struct AIConversation: Codable, Identifiable, Sendable {
    let id: UUID
    var provider: String
    var title: String
    /// CLI'nın oturum kimliği; sohbete devam ederken `--resume` / `--conversation` ile verilir.
    var sessionID: String?
    var model: String
    var effort: String
    var updatedAt: Date
    var messages: [AIChat.Message]
    /// İnternet araçları açık sohbet (ör. Müzik › "Bu şarkı ne anlatıyor?"); devam soruları da internetli.
    var webAccess: Bool?
    /// `true`: CLI bu sohbetin kendi klasöründe (`AI/attachments/<id>/`) çalışır, yani sadece bu
    /// sohbetin eklerini okuyabilir. `nil`: eski sohbet; CLI oturumu `AI/` klasörüne bağlı olduğu
    /// için devam edebilmek adına orada çalışmaya devam eder.
    var isolatedFolder: Bool?
}

/// AI sekmesinin sohbet durumu ve geçmişi. Panel kapanıp açılınca kaybolmasın diye görünümün
/// dışında yaşar. Geçmiş `Application Support/NotchPoint/AI/history.json` dosyasındadır.
@Observable
final class AIChat {
    static let shared = AIChat()
    static let maxConversations = 20

    nonisolated struct Message: Identifiable, Codable, Sendable {
        enum Role: String, Codable, Sendable { case user, assistant }

        var id = UUID()
        let role: Role
        var text: String
        var isThinking = false
        var isError = false
        /// Ara durum (ör. "Araç kullanıyor: …").
        var status: String?
        /// Soru gönderildikten sonra ilk kelimenin gelme süresi.
        var firstTokenSeconds: Double?
        var totalSeconds: Double?
        var modelTitle: String?
        var effort: String?
        /// Soruya eklenen dosyaların adları (gösterim için).
        var attachmentNames: [String]?
    }

    /// Soru kutusuna bırakılmış, henüz gönderilmemiş dosyalar.
    private(set) var pendingAttachments: [URL] = []
    static let maxAttachments = 5
    static let maxAttachmentBytes = 30 * 1024 * 1024

    private(set) var messages: [Message] = []
    private(set) var isRunning = false
    private(set) var provider: AIProvider
    private(set) var modelOptions: [AIModelOption] = []
    private(set) var conversations: [AIConversation] = []
    /// Ekrandaki sohbet; `nil` ise henüz soru sorulmamış yeni sohbet.
    private(set) var currentConversationID: UUID?
    var model: String
    var effort: String
    /// ⌥ Space ile açılınca soru kutusuna odaklanma isteği (görünüm bunu izler).
    private(set) var inputFocusRequest = 0
    /// "AI'a sor" ile gelen, soru kutusuna yazılacak metin (görünüm alır ve temizler).
    @ObservationIgnored private var draftText: String?
    private(set) var draftRequest = 0

    @ObservationIgnored private var sessionID: String?
    /// Ekrandaki sohbette AI internette arayabilir mi (varsayılan kapalı).
    private(set) var webAccess = false
    /// Ekrandaki sohbet kendi klasöründe mi çalışıyor (yeni sohbetler hep öyle).
    @ObservationIgnored private var usesIsolatedFolder = true
    /// Sağlayıcı başına model listesi; uygulama açıkken bir kez alınır (`agy models` ~saniyeler sürüyor).
    @ObservationIgnored private var modelCache: [AIProvider: [AIModelOption]] = [:]

    /// Soruya eklenen, sohbette sadece etiketiyle görünen metin.
    struct QuestionContext {
        let label: String
        let text: String
    }
    @ObservationIgnored private var pendingContext: QuestionContext?
    /// Yeni sohbete ilk sorudan farklı bir ad verilecekse (ör. "Şarkılar").
    @ObservationIgnored private var pendingTitle: String?
    @ObservationIgnored private var task: Task<Void, Never>?

    /// CLI'ların çalıştığı boş klasör (dosyalara erişilmesin); geçmiş dosyası da burada.
    @ObservationIgnored private let directory: URL = {
        let directory = AppSupport.directory.appending(path: "AI", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()
    @ObservationIgnored private var historyURL: URL { directory.appending(path: "history.json") }

    private init() {
        let provider = AIProvider(rawValue: AppSettings.shared.aiProvider) ?? .claude
        self.provider = provider
        model = provider.defaultModel
        effort = AppSettings.shared.aiEffort
        loadHistory()
        loadModels()
    }

    var modelTitle: String {
        modelOptions.first { $0.id == model }?.title ?? model
    }

    /// Seçili sağlayıcının sohbetleri, en yeni üstte.
    var providerConversations: [AIConversation] {
        conversations.filter { $0.provider == provider.rawValue }
    }

    func requestInputFocus() {
        inputFocusRequest += 1
    }

    /// Sağ tık › "AI'a sor": seçilen sağlayıcıda yeni sohbet açar, metni soru kutusuna,
    /// dosyaları eke hazırlar. Gönderme kullanıcıya kalır (sorusunu yazar).
    func prepareQuestion(text: String?, files: [URL], provider target: AIProvider) {
        if !isRunning {
            if target != provider {
                select(target)
            } else {
                newChat()
            }
            pendingAttachments = []
        }
        addAttachments(files)
        if let text, !text.isEmpty {
            draftText = text
            draftRequest += 1
        }
        requestInputFocus()
    }

    /// Hazır soru (ör. Müzik › "Bu şarkı ne anlatıyor?"): yeni sohbette hemen gönderilir.
    /// Bir cevap sürüyorsa yarıda kesilmez; soru kutusuna hazırlanır.
    /// - Parameter allowWeb: Bu sohbette AI internette arayıp sayfa okuyabilir.
    /// - Parameter context: Soruya eklenen metin (ör. şarkı sözleri). AI'a gider; sohbette sadece
    ///   etiketi (`label`) ek olarak görünür.
    /// - Parameter conversationTitle: Verilirse bu adlı sohbete devam edilir (ör. "Şarkılar");
    ///   o sağlayıcıda yoksa bu adla yeni sohbet açılır.
    func askNow(
        _ prompt: String,
        provider target: AIProvider,
        allowWeb: Bool = false,
        context: QuestionContext? = nil,
        conversationTitle: String? = nil
    ) {
        guard !isRunning else {
            prepareQuestion(text: prompt, files: [], provider: target)
            return
        }
        if let conversationTitle,
           let existing = conversations.first(where: { $0.provider == target.rawValue && $0.title == conversationTitle }) {
            open(existing)
        } else {
            if target != provider {
                select(target)
            } else {
                newChat()
            }
            pendingTitle = conversationTitle
        }
        pendingAttachments = []
        webAccess = allowWeb
        pendingContext = context
        send(prompt)
    }

    /// Görünüm soru kutusuna yazmak için bir kez alır.
    func takeDraft() -> String? {
        defer { draftText = nil }
        return draftText
    }

    // MARK: - Sağlayıcı ve sohbet seçimi

    func select(_ newProvider: AIProvider) {
        guard newProvider != provider else { return }
        provider = newProvider
        newChat()
        loadModels()
    }

    /// Geçmişten bir sohbeti açar; yeni soru aynı CLI oturumundan devam eder.
    func open(_ conversation: AIConversation) {
        stop()
        if let conversationProvider = AIProvider(rawValue: conversation.provider), conversationProvider != provider {
            provider = conversationProvider
            loadModels()
        }
        currentConversationID = conversation.id
        messages = conversation.messages
        sessionID = conversation.sessionID
        model = conversation.model
        effort = conversation.effort
        webAccess = conversation.webAccess ?? false
        usesIsolatedFolder = conversation.isolatedFolder ?? false
    }

    /// Yeni sohbet; model ve düşünme seviyesi Ayarlar'daki varsayılanlara döner.
    func newChat() {
        stop()
        currentConversationID = nil
        messages = []
        sessionID = nil
        webAccess = false
        usesIsolatedFolder = true
        model = provider.defaultModel
        effort = AppSettings.shared.aiEffort
    }

    func delete(_ conversation: AIConversation) {
        conversations.removeAll { $0.id == conversation.id }
        if currentConversationID == conversation.id { newChat() }
        discardFiles(of: conversation)
        saveHistory()
    }

    /// Listeden düşen sohbetin ekleri ve CLI'nın kendi oturum kaydı silinir.
    private func discardFiles(of conversation: AIConversation) {
        removeAttachmentFolder(for: conversation.id)
        if let sessionID = conversation.sessionID, let provider = AIProvider(rawValue: conversation.provider) {
            Task { await provider.deleteSession(sessionID) }
        }
    }

    // MARK: - Ekler

    /// Sürükle-bırak ile gelen dosyalar. Klasörler, 30 MB'tan büyük dosyalar ve
    /// 5'ten fazlası alınmaz. Dönüş: reddedilen dosya sayısı.
    @discardableResult
    func addAttachments(_ urls: [URL]) -> Int {
        var rejected = 0
        for url in urls {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            let isFile = values?.isDirectory == false
            let size = values?.fileSize ?? 0
            guard isFile, size <= Self.maxAttachmentBytes,
                  pendingAttachments.count < Self.maxAttachments,
                  !pendingAttachments.contains(where: { $0.normalizedPath == url.normalizedPath })
            else {
                rejected += 1
                continue
            }
            pendingAttachments.append(url)
        }
        return rejected
    }

    func removeAttachment(_ url: URL) {
        pendingAttachments.removeAll { $0 == url }
    }

    private func attachmentFolder(for conversationID: UUID) -> URL {
        directory.appending(path: "attachments/\(conversationID.uuidString)", directoryHint: .isDirectory)
    }

    /// CLI'nın çalıştığı klasör. Claude çalışma klasörünün içini okuyabilir, dışını okuyamaz
    /// (`--permission-mode dontAsk`); bu yüzden yeni sohbetler sadece kendi ek klasörlerinde çalışır
    /// ve başka sohbetlerin eklerine veya geçmiş dosyasına erişemez.
    private func workingDirectory(for conversationID: UUID?) -> URL {
        guard usesIsolatedFolder, let conversationID else { return directory }
        let folder = attachmentFolder(for: conversationID)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Ekleri sohbetin klasörüne kopyalar (APFS'te klon: anında, ek yer harcamaz) ve
    /// çalışma klasörüne göre yollarını döner. AI dosyaları buradan okur.
    private func stageAttachments(_ urls: [URL], conversationID: UUID) -> [String] {
        let folder = attachmentFolder(for: conversationID)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        return urls.compactMap { url in
            var destination = folder.appending(path: url.lastPathComponent)
            // Aynı adlı dosya varsa başına sayı ekle.
            var counter = 1
            while FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
                destination = folder.appending(path: "\(counter)-\(url.lastPathComponent)")
                counter += 1
            }
            guard (try? FileManager.default.copyItem(at: url, to: destination)) != nil else { return nil }
            // Kendi klasöründe çalışan sohbette dosya doğrudan çalışma klasöründe.
            return usesIsolatedFolder
                ? destination.lastPathComponent
                : "attachments/\(conversationID.uuidString)/\(destination.lastPathComponent)"
        }
    }

    private func removeAttachmentFolder(for conversationID: UUID) {
        let folder = attachmentFolder(for: conversationID)
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    private func loadModels() {
        let current = provider
        if let cached = modelCache[current] {
            modelOptions = cached
            return
        }
        modelOptions = []
        Task {
            let options = await current.models()
            // Boş liste (CLI hata verdi) saklanmaz; sonraki geçişte yeniden denenir.
            if !options.isEmpty { modelCache[current] = options }
            guard current == provider else { return }
            modelOptions = options
        }
    }

    // MARK: - Soru sorma

    func send(_ prompt: String) {
        var trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachments = pendingAttachments
        guard !trimmed.isEmpty || !attachments.isEmpty, !isRunning else { return }
        if trimmed.isEmpty {
            trimmed = attachments.count == 1 ? "Bu dosyaya bakar mısın?" : "Bu dosyalara bakar mısın?"
        }

        if currentConversationID == nil {
            startConversation(title: pendingTitle ?? trimmed)
        }
        pendingTitle = nil

        // Ekler sohbetin klasörüne alınır; soruya yolları eklenir ki AI okuyabilsin.
        var cliPrompt = trimmed
        if let conversationID = currentConversationID, !attachments.isEmpty {
            let paths = stageAttachments(attachments, conversationID: conversationID)
            if !paths.isEmpty {
                cliPrompt = "Ekli dosyalar (çalışma klasörüne göre):\n"
                    + paths.map { "- \($0)" }.joined(separator: "\n")
                    + "\n\n" + trimmed
            }
        }
        pendingAttachments = []

        var attachmentNames = attachments.map(\.lastPathComponent)
        if let context = pendingContext {
            cliPrompt += "\n\n" + context.text
            attachmentNames.append(context.label)
        }
        pendingContext = nil

        messages.append(Message(
            role: .user,
            text: trimmed,
            attachmentNames: attachmentNames.isEmpty ? nil : attachmentNames
        ))
        messages.append(Message(
            role: .assistant,
            text: "",
            modelTitle: modelTitle,
            effort: provider.supportsEffort ? effort : nil
        ))
        let index = messages.count - 1
        let conversationID = currentConversationID
        isRunning = true

        let start = Date.now
        let stream = provider.ask(
            cliPrompt,
            model: model,
            effort: effort,
            resumeSessionID: sessionID,
            workingDirectory: workingDirectory(for: currentConversationID),
            hasAttachments: !attachments.isEmpty,
            allowWeb: webAccess
        )

        task = Task {
            // Gelen kelimeler biriktirilip en fazla 50 ms'de bir ekrana yazılır. Her kelimede yazınca
            // bütün mesaj listesi saniyede onlarca kez yeniden çiziliyordu.
            var pendingText = ""
            var lastFlush = Date.distantPast
            @MainActor func flushText() {
                guard !pendingText.isEmpty else { return }
                messages[index].text += pendingText
                pendingText = ""
                lastFlush = .now
            }

            do {
                for try await event in stream {
                    guard currentConversationID == conversationID else { break }
                    switch event {
                    case .started(let id):
                        sessionID = id
                    case .thinking:
                        // Düşünme parçaları yüzlerce gelir; her birinde yazmak listeyi baştan çizdiriyordu.
                        if messages[index].text.isEmpty, !messages[index].isThinking {
                            messages[index].isThinking = true
                        }
                    case .status(let status):
                        flushText()
                        messages[index].status = status
                    case .text(let chunk):
                        if messages[index].firstTokenSeconds == nil {
                            messages[index].firstTokenSeconds = Date.now.timeIntervalSince(start)
                            messages[index].isThinking = false
                        }
                        pendingText += chunk
                        // İlk kelime hemen görünür (lastFlush başta çok eski).
                        if Date.now.timeIntervalSince(lastFlush) >= 0.05 { flushText() }
                    case .finished(let isError, let message):
                        flushText()
                        if isError {
                            messages[index].isError = true
                            messages[index].text = message ?? "Bir hata oluştu."
                        } else if messages[index].text.isEmpty, let message {
                            // Akış gelmediyse tam cevap sonuçtan alınır.
                            messages[index].text = message
                        }
                    }
                }
            } catch {
                // CLI asıl hatayı sonuç satırında söyleyip (ör. giriş/limit) ardından hata koduyla kapanır.
                // O mesaj zaten yazıldıysa çıkış hatası onun üstüne yazılmaz; yoksa asıl sebep bir an
                // görünüp "CLI hata verdi." ile siliniyordu.
                if currentConversationID == conversationID, !messages[index].isError {
                    messages[index].isError = true
                    messages[index].text = error.localizedDescription
                }
            }

            if currentConversationID == conversationID {
                // Durdurulunca biriken son kelimeler kaybolmasın.
                if !messages[index].isError { flushText() }
                messages[index].isThinking = false
                messages[index].status = nil
                messages[index].totalSeconds = Date.now.timeIntervalSince(start)
                if messages[index].text.isEmpty, !messages[index].isError {
                    messages[index].text = "(Durduruldu)"
                }
                storeCurrentConversation()
            }
            isRunning = false
        }
    }

    func stop() {
        task?.cancel()
    }

    // MARK: - Geçmiş

    private func startConversation(title: String) {
        let conversation = AIConversation(
            id: UUID(),
            provider: provider.rawValue,
            title: String(title.replacingOccurrences(of: "\n", with: " ").prefix(80)),
            sessionID: nil,
            model: model,
            effort: effort,
            updatedAt: .now,
            messages: [],
            webAccess: webAccess ? true : nil,
            isolatedFolder: usesIsolatedFolder ? true : nil
        )
        conversations.insert(conversation, at: 0)
        currentConversationID = conversation.id
        if conversations.count > Self.maxConversations {
            let dropped = conversations[Self.maxConversations...]
            dropped.forEach(discardFiles(of:))
            conversations.removeLast(conversations.count - Self.maxConversations)
        }
    }

    /// Ekrandaki sohbeti kaydeder ve listenin en üstüne taşır.
    private func storeCurrentConversation() {
        guard let id = currentConversationID, let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        var conversation = conversations.remove(at: index)
        conversation.messages = messages
        conversation.sessionID = sessionID
        conversation.model = model
        conversation.effort = effort
        conversation.webAccess = webAccess ? true : nil
        conversation.updatedAt = .now
        conversations.insert(conversation, at: 0)
        saveHistory()
    }

    private func loadHistory() {
        guard let data = try? Data(contentsOf: historyURL),
              let stored = try? JSONDecoder().decode([AIConversation].self, from: data)
        else { return }
        conversations = Array(stored.prefix(Self.maxConversations))
    }

    private func saveHistory() {
        let snapshot = conversations
        let url = historyURL
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
