//
//  ThreadSummary.swift
//  NotchPoint
//

import Foundation

/// Kısa özeti kendisi yazmayan ajanlarda satırda görünen yazı: cevabın ilk paragrafı.
enum ThreadSummary {
    /// ":" ile biten paragraf tek başına bir şey söylemez, ardından gelen de (listeyse bütün maddeleri) eklenir.
    static func firstParagraph(_ response: String) -> String? {
        let blocks = MarkdownBlocks.parse(response)
        guard let start = blocks.firstIndex(where: { if case .paragraph = $0 { true } else { false } }) ?? blocks.indices.first
        else { return nil }
        let first = plain(blocks[start])
        let rest = blocks[(start + 1)...]
        guard first.hasSuffix(":"), let next = rest.first else { return first }
        let items = rest.prefix { if case .listItem = $0 { true } else { false } }
        return first + " " + (items.isEmpty ? plain(next) : items.map { plain($0) }.joined(separator: " · "))
    }

    /// Biçimsiz, tek satır.
    private static func plain(_ block: MarkdownBlocks.Block) -> String {
        let text = switch block {
        case .paragraph(let line), .heading(_, let line), .listItem(_, _, let line): String(MarkdownBlocks.inline(line).characters)
        case .code(_, let code): code
        }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
