//
//  AgentThread.swift
//  NotchPoint
//

import SwiftUI

/// Panelin / çentiğin ajan yüzünden tepki vermesi gereken durumlar (`NotchWindowController` dinler).
enum AgentAttention {
    /// Yeni bildirim (onay bekliyor, işini bitirdi…): çentik ajanın renginde kısa süre yanıp söner.
    case notice(CodingAgent)
    /// Ayarlarda ışık rengini denerken: sadece yanıp söner, bildirim sayılmaz.
    case preview(CodingAgent)
}

/// Bir ajan sohbetinin çentikteki tek kartı: sadece son tur. Senin son mesajın, o anki durum, onay bekleyen
/// işler ve son cevap. Yeni cevap gelince eskisinin yerine geçer; geçmiş birikmez (uzun sohbet ajanın kendisinde).
struct AgentThread: Identifiable {
    enum Phase: Equatable {
        /// Ajan çalışıyor (yanıt gönderildi ya da adım geldi).
        case working
        case finished
        case failed
        case stopped
    }

    /// Ana konuşmanın kimliği (alt ajanların adımları da ana sohbetin kartına düşer).
    let id: String
    let agent: CodingAgent
    var phase: Phase = .working
    /// Senin son mesajın (hook'tan ya da çentikten gönderdiğin yanıt).
    var userMessage: String? {
        didSet {
            messageSender = nil
            spawnTask = nil
        }
    }
    /// Son mesaj senden değil başka bir ajandan geldiyse onun adı. Mesajdan sonra yazılır; yeni mesaj siler.
    var messageSender: String?
    /// Mesaj, sohbeti açan ajanın verdiği ilk göreve benziyor; doğrulanınca mesajın yerine geçer (`AgentInbox.loadDetails`).
    var spawnTask: String?
    /// Ajanın son cevabı (bitince).
    var response: String? {
        didSet { firstParagraph = response.flatMap { ThreadSummary.firstParagraph($0) } }
    }
    /// Cevabın ilk paragrafı; her çizimde uzun cevap yeniden taranmasın diye saklanır.
    private(set) var firstParagraph: String?
    /// Claude'un tur sonunda kendi yazdığı kısa özet (`wrap_up`).
    var recap: String?
    /// Süren turda gelen özet; tur bitince `recap` olur. Özetsiz biten turda eskisi yeni cevabın yanında kalmasın.
    var nextRecap: String?
    /// Onay bekleyen işler.
    var steps: [AgentStep] = []
    /// Claude: oturumun açık olduğu uygulama (Claude, Terminal, VS Code…).
    var hostBundleID: String?
    /// Claude uygulamasının bu oturuma verdiği kimlik (`local_…`); "Aç" ile tam o oturum açılır. Terminalde yok.
    var hostSessionID: String?
    /// Claude ve Codex: oturum kaydının dosyası; başlık ve sohbeti kimin açtığı buradan okunur.
    var transcriptPath: String?
    /// Claude uygulamasının tur sonunda çizdiği soru kutusu ("Commit'leyeyim mi?" + düğmeler).
    var closingQuestion: ClosingQuestion?
    /// Claude: tur sürerken oturum kaydının takibi (ClaudeTranscript); tur bitince bırakılır.
    var watch: ThreadWatch?
    /// Sohbetin kendi uygulamasındaki adı (`ThreadTitle`); bulunamadıysa yok.
    var title: String?
    /// Uygulama yeniden açılınca da değişmeyen kimlik (`ThreadOrigin`); bağlar bununla hatırlanır.
    var stableID: String?
    var linkKey: String { stableID ?? id }
    /// Claude: son olayın geldiği iç kimlik. Claude onu sohbet sürerken değiştirebiliyor, kart aynı kalır.
    var liveSession: String?
    var displayName: String { title ?? agent.name }
    /// İğnelendiği an; iğneliler bekleyenlerin hemen altında durur. `nil`: iğneli değil.
    var pinnedAt: Date?
    var isPinned: Bool { pinnedAt != nil }
    var updated = Date.now
    /// Son durum değişikliği; "Çalışıyor · 2 dk" için.
    var phaseSince = Date.now

    var replyDraft = ""
    var isSending = false
    var replyProblem: String?
    /// Çentikten durdurma sürüyor / neden olmadı.
    var isStopping = false
    var stopProblem: String?

    var isWaiting: Bool { !steps.isEmpty }
    /// Satırda ve sol kartta düğmeleri görünen tur sonu sorusu; bekleyen bir iş varken onun yeri işin.
    var shownClosingQuestion: ClosingQuestion? { steps.isEmpty && phase != .working ? closingQuestion : nil }

    /// Satırdaki kısa özet: Claude'un kendi özeti, yoksa cevabın ilk paragrafı.
    var summary: String? { phase == .working ? nil : recap ?? firstParagraph }

    /// Şu an çentikten yazılabilir mi. Bağlı sohbete yazılmaz, yanıt üst ajana gider.
    var canReply: Bool { takesReply && AccessibilityAccess.shared.isTrusted }
    /// Yazılamamasının tek sebebi Erişilebilirlik izni.
    var needsAccessToReply: Bool { takesReply && !AccessibilityAccess.shared.isTrusted }
    private var takesReply: Bool { phase != .working && acceptsReplies && AgentInbox.shared.lead(of: self) == nil }
    /// İzin olsa tur sonu sorusu çentikten cevaplanır mı. Bağlı sohbette de, ama sadece hazır seçenekle; cevap üst ajana değil
    /// ona gider.
    private var takesClosingAnswer: Bool {
        phase != .working && acceptsReplies && (closingQuestion?.choices.isEmpty == false || AgentInbox.shared.lead(of: self) == nil)
    }
    var canAnswerClosing: Bool { takesClosingAnswer && AccessibilityAccess.shared.isTrusted }
    /// Cevaplanamamasının tek sebebi Erişilebilirlik izni.
    var needsAccessForClosing: Bool { takesClosingAnswer && !AccessibilityAccess.shared.isTrusted }
    var canStop: Bool { phase == .working && !isWaiting && acceptsReplies && AccessibilityAccess.shared.isTrusted }

    /// Seçenekli soru çentikten cevaplanabilir mi. Claude'da cevap hook'a yazılır, ötekinde pencereye basılır.
    var canAnswerQuestions: Bool { agent == .claudeCode || AccessibilityAccess.shared.isTrusted }

    /// Tek soru, tek seçim ve en çok üç seçenekse seçenekleri: düğmeleri satırda durabilir. Değilse `nil`.
    func shortOptions(of step: AgentStep) -> [AgentQuestion.Option]? {
        guard canAnswerQuestions, step.questions.count == 1, let question = step.questions.first, !question.allowsMultiple,
              question.options.count <= 3 else { return nil }
        return question.options
    }

    /// Sohbeti kendi uygulamasında açan düğmenin adı.
    var openTitle: String {
        if agent == .antigravity { return loc("Gemini'de aç") }
        if agent == .codex, hostSessionID != nil { return loc("ChatGPT'de aç") }
        return hostSessionID != nil ? loc("Claude'da aç") : loc("Uygulamayı öne getir")
    }

    /// Amblemin köşesindeki durum işareti.
    static let waitingBadge: (symbol: String, tint: Color) = ("hand.raised.fill", .orange)
    var badge: (symbol: String, tint: Color) {
        if isWaiting { return Self.waitingBadge }
        switch phase {
        case .working: return ("ellipsis", .blue)
        case .finished: return ("checkmark", .green)
        case .failed: return ("exclamationmark", .red)
        case .stopped: return ("stop.fill", .gray)
        }
    }

    var statusText: String {
        switch phase {
        case .working: isStopping ? loc("Durduruluyor…") : loc("Çalışıyor")
        case .finished: loc("Bitti")
        case .failed: loc("Hata verdi")
        case .stopped: loc("Durdu")
        }
    }

    /// Çentikten mesaj gönderilebilir mi (izin ayrıca gerekir). Claude'da oturum Claude uygulamasında olmalı;
    /// terminaldeki ya da VS Code'daki oturuma yazılamaz.
    var acceptsReplies: Bool {
        switch agent {
        case .antigravity: true
        case .claudeCode: hostSessionID != nil && hostBundleID == ClaudeMessenger.bundleID
        case .codex: hostSessionID != nil
        }
    }
}

/// Çentikten ajanın uygulamasına mesaj göndermenin sonucu (GeminiMessenger, ClaudeMessenger).
enum SendOutcome: Sendable {
    case sent
    /// Sohbet uygulamada bulunamadı ya da açılmadı.
    case conversationNotFound
    /// Uygulamanın mesaj kutusunda yarım yazılmış bir taslak var; üzerine yazılmaz.
    case draftInBox
    /// Yazı kutuya tam girmedi ya da gönderilemedi.
    case failed
    /// Pencere alta alınmış ya da uygulama gizli; öne getirmeden yazılamıyor.
    case windowHidden
    case notTrusted
}

/// Tur bittikten sonra sorulan soru. Bekleyen bir hook yok, cevap yeni bir mesaj demek: seçenek, Erişilebilirlik
/// izni varsa sohbete mesaj olarak gider; yoksa soru sadece gösterilir.
struct ClosingQuestion: Identifiable {
    let id = UUID()
    let text: String
    let choices: [String]
}

/// Bırakılınca görevi iptal eder: kart nereden kaldırılırsa kaldırılsın takip sürmesin.
final class ThreadWatch {
    private let task: Task<Void, Never>

    init(_ task: Task<Void, Never>) {
        self.task = task
    }

    deinit { task.cancel() }
}

/// Onay bekleyen tek iş: komut, dosya yolu…
struct AgentStep: Identifiable {
    let id = UUID()
    /// "Komut çalıştırmak istiyor" gibi.
    let title: String
    /// Komutun kendisi ya da dosya yolu (Gemini'deki soruyu bulmak için de kullanılır).
    let target: String
    /// Adımın geldiği konuşma (alt ajansa ana sohbetten farklı); soruyu Gemini'de bulmak için.
    let conversationID: String
    let date = Date.now
    /// Ajanın bunu istemeden hemen önce yazdığı metin (`StepPreface`); okuma görünümünde isteğin üstünde durur.
    var preface: String?
    /// `target` bir komut; satırda tek başına anlaşılır (dosya yolunda ne yapılacağı da yazılır).
    var isCommand = false
    /// Claude: işi isteyen alt ajan. Arka planda çalışabilir; ana turun bitmesi onun isteğini düşürmez.
    var agentID: String?
    /// O alt ajanın adı ("Explore", "code-reviewer"…).
    var agentName: String?
    /// Alt ajanın kendi kaydının takibi (Claude'un penceresinden cevaplanırsa adım kalksın).
    var watch: ThreadWatch?
    /// Claude: kararı bekleyen hook (İzin ver / Reddet buna yazılır). Gemini'de yok, orada pencereye basılır.
    var request: AgentSocketRequest?
    /// Codex: izni ChatGPT penceresindeki soruya basarak verilen iş; değer, sorunun altında yazan gerekçe (doğru soruyu
    /// tanımak için). `nil`: öyle bir iş değil.
    var windowPromptReason: String?
    /// Claude'un planı: çentikte okunmaz ve onaylanmaz (uzun iş, en geniş yetki), kart sadece oturumu açar.
    var isPlan = false
    /// Özel başlığı olmayan araçta (ör. MCP) ekranda `title` ve `target` yerine görünen okunur hâli.
    var tool: ToolSummary?
    /// Claude'un seçenekli sorusu: sorular, aracın girdisi (cevapla birlikte geri verilir), işaretlenenler
    /// (soru sırası → seçenek sıraları) ve kendi yazdığın cevaplar. Modelde durur, panel kapanıp açılınca kaybolmaz.
    var questions: [AgentQuestion] = []
    var input: [String: Any] = [:]
    var picks: [Int: Set<Int>] = [:]
    var typed: [Int: String] = [:]
    /// Birden çok soruda ekrandaki sorunun sırası.
    var page = 0

    /// Sorunun gidecek cevabı: işaretlenen seçenekler ve/veya yazdığın (çokluysa virgüllü). Boşsa cevap yok.
    func answer(to question: Int) -> String {
        let picked = (picks[question] ?? []).sorted().map { questions[question].options[$0].label }
        let own = (typed[question] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return (picked + (own.isEmpty ? [] : [own])).joined(separator: ", ")
    }
    var isAnswering = false
    var problem: String?
}
