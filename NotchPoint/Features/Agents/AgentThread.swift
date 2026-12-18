//
//  AgentThread.swift
//  NotchPoint
//

import Foundation

/// Panelin / çentiğin ajan yüzünden tepki vermesi gereken durumlar (`NotchWindowController` dinler).
enum AgentAttention {
    /// Gerçek onay kartı bekliyor (Claude Code aşaması için): panel AI sekmesinde açılır, cevaba kadar açık kalır.
    case approval
    /// Onay bekleyen kalmadı.
    case settled
    /// Yeni bildirim (onay bekliyor, işini bitirdi…): çentik ajanın renginde kısa süre yanıp söner.
    case notice(CodingAgent)
}

/// Hook'un cevap beklediği gerçek onay (Gemini'de kullanılmıyor; Claude Code aşaması için).
struct PendingApproval: Identifiable {
    let id = UUID()
    let agent: CodingAgent
    /// "Komut çalıştırmak istiyor" gibi.
    let action: String
    /// Komutun kendisi ya da dosya yolu.
    let detail: String
    /// Ajanın kendi kısa açıklaması (İngilizce gelebilir).
    let summary: String?
    let request: AgentSocketRequest
}

/// Bir ajan sohbetinin çentikteki tek kartı: sadece son tur. Senin son mesajın, o anki durum, Gemini'nin
/// soracağı işler ve son cevap. Yeni cevap gelince eskisinin yerine geçer; geçmiş birikmez (uzun sohbet Gemini'de).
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
    /// Senin son mesajın (hook'un `lastUserInput`'u ya da çentikten gönderdiğin yanıt).
    var userMessage: String?
    /// Gemini'nin son cevabı (bitince).
    var response: String?
    /// Gemini'nin kendi penceresinde soracağı işler (sırayla gelir).
    var steps: [AgentStep] = []
    var updated = Date.now
    /// Son durum değişikliği; "Çalışıyor · 2 dk" için.
    var phaseSince = Date.now

    var isReplying = false
    var replyDraft = ""
    var isSending = false
    var replyProblem: String?

    var isWaiting: Bool { !steps.isEmpty }
}

/// Gemini'nin onay soracağı tek iş: komut ya da dosya yolu.
struct AgentStep: Identifiable {
    let id = UUID()
    /// "Komut çalıştırmak istiyor" gibi.
    let title: String
    /// Komutun kendisi ya da dosya yolu (Gemini'deki soruyu bulmak için de kullanılır).
    let target: String
    /// Adımın geldiği konuşma (alt ajansa ana sohbetten farklı); soruyu Gemini'de bulmak için.
    let conversationID: String
    var isAnswering = false
    var problem: String?
}
