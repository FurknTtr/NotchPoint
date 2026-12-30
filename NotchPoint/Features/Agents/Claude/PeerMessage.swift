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
