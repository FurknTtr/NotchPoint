//
//  PeerMessage.swift
//  NotchPoint
//

import Foundation

/// Başka bir Claude oturumunun gönderdiği mesaj. Claude onu kişinin mesajı gibi, açıklamalarla sarılı veriyor (ölçüldü):
/// `Another Claude session sent a message: <cross-session-message from="…" from-name="…">…</cross-session-message> This came…`
struct PeerMessage {
    let sender: String
    let text: String

    /// `nil`: böyle bir mesaj değil. Etiketi mesajının içinde kendin yazdıysan da değil, başta durmalı.
    init?(_ prompt: String) {
        let pattern = #/^(?:Another Claude session sent a message:\s*)?<cross-session-message\b([^>]*)>([\s\S]*)</cross-session-message>/#
        guard let match = prompt.firstMatch(of: pattern) else { return nil }
        text = match.2.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let name = match.1.firstMatch(of: #/\bfrom-name="([^"]*)"/#).map { String($0.1) } ?? ""
        sender = name.isEmpty ? loc("Başka bir ajan") : name
    }
}

/// Başka bir oturumun açtığı sohbetin ilk mesajı; uygulama onu hep aynı kalıpta kuruyor (14 kaydın 14'ünde):
/// `Background (from the session that started this one): … Task: … Shared notes folder for this group of sessions …`
/// Kalıbı kişi de yazabilir; oturumu gerçekten bir ajanın açtığı ayrıca `ThreadOrigin`'den doğrulanır.
enum SpawnTask {
    /// Sadece görevin kendisi; kalıp tutmazsa `nil`.
    static func text(in prompt: String) -> String? {
        let pattern = #/^Background \(from the session that started this one\):\n[\s\S]*?\n\nTask:\n([\s\S]+)$/#
        guard let match = prompt.firstMatch(of: pattern) else { return nil }
        let task = match.1.replacing(#/\n\nShared notes folder for this group of sessions[^\n]*\s*$/#, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return task.isEmpty ? nil : task
    }
}
