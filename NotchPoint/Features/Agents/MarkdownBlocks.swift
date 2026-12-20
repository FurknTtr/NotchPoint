//
//  MarkdownBlocks.swift
//  NotchPoint
//

import SwiftUI

/// Ajan cevabı için küçük markdown çizici: kod blokları, başlıklar, listeler, paragraflar. Satır içi biçim
/// (kalın, italik, `kod`, bağlantı) sistemin markdown'ıyla. Kod blokları ayrıca ayrılıyor çünkü satır içi
/// ayrıştırma ``` bloğunu kod parçası sayıp satır sonlarını boşluğa çeviriyordu (kod tek satıra iniyordu).
struct MarkdownBlocks: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(Self.parse(text).enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
    }

    @ViewBuilder
    private func view(for block: Block) -> some View {
        switch block {
        case .paragraph(let line):
            Text(Self.inline(line))
                .frame(maxWidth: .infinity, alignment: .leading)
        case .heading(let level, let line):
            Text(Self.inline(line))
                .font(.system(size: level <= 2 ? 13 : 12, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.top, 2)
        case .listItem(let marker, let indent, let line):
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(verbatim: marker)
                    .foregroundStyle(.white.opacity(0.5))
                Text(Self.inline(line))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, CGFloat(indent) * 12)
        case .code(let language, let code):
            CodeBlockView(language: language, code: code)
        }
    }

    // MARK: - Ayrıştırma

    enum Block {
        case paragraph(String)
        case heading(Int, String)
        case listItem(marker: String, indent: Int, String)
        case code(language: String?, String)
    }

    static func parse(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        var code: [String]?
        var language: String?

        func flushParagraph() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))) }
            paragraph = []
        }

        for rawLine in text.components(separatedBy: "\n") {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if let lines = code {
                    blocks.append(.code(language: language, lines.joined(separator: "\n")))
                    code = nil
                } else {
                    flushParagraph()
                    let tag = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
                    language = tag.isEmpty ? nil : tag
                    code = []
                }
                continue
            }
            if code != nil {
                code?.append(rawLine)
                continue
            }
            if trimmed.isEmpty {
                flushParagraph()
                continue
            }
            if let heading = heading(trimmed) {
                flushParagraph()
                blocks.append(heading)
            } else if let item = listItem(rawLine) {
                flushParagraph()
                blocks.append(item)
            } else {
                paragraph.append(trimmed)
            }
        }
        if let lines = code { blocks.append(.code(language: language, lines.joined(separator: "\n"))) }
        flushParagraph()
        return blocks
    }

    private static func heading(_ line: String) -> Block? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes), line.dropFirst(hashes).first == " " else { return nil }
        return .heading(hashes, String(line.dropFirst(hashes + 1)))
    }

    private static func listItem(_ line: String) -> Block? {
        let indent = line.prefix { $0 == " " }.count / 2
        let body = line.trimmingCharacters(in: .whitespaces)
        if let first = body.first, "-*+".contains(first), body.dropFirst().first == " " {
            return .listItem(marker: "•", indent: indent, String(body.dropFirst(2)))
        }
        let digits = body.prefix { $0.isNumber }
        if !digits.isEmpty, digits.count <= 3 {
            let rest = body.dropFirst(digits.count)
            if let mark = rest.first, ".)".contains(mark), rest.dropFirst().first == " " {
                return .listItem(marker: "\(digits).", indent: indent, String(rest.dropFirst(2)))
            }
        }
        return nil
    }

    static func inline(_ line: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: line, options: options)) ?? AttributedString(line)
    }
}

/// Kod bloğu: dil adı + Kopyala, eşit aralıklı yazı, satırlar korunur; uzun satır yana kaydırılır.
private struct CodeBlockView: View {
    let language: String?
    let code: String
    @Environment(RowSwipeTracker<AgentThread.ID>.self) private var swipe: RowSwipeTracker<AgentThread.ID>?
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: language ?? "kod")
                    .foregroundStyle(.white.opacity(0.45))
                Spacer()
                Button(copied ? loc("Kopyalandı") : loc("Kopyala")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    ClipboardMonitor.shared.noteOwnCopy()
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.6))
            }
            .font(.system(size: 10, weight: .medium))
            ScrollView(.horizontal, showsIndicators: false) {
                Text(verbatim: code)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .textSelection(.enabled)
                    .fixedSize()
            }
            // Uzun kod satırı yana kaydırılırken kart kaymasın.
            .onHover { swipe?.isPaused = $0 }
            .onDisappear { swipe?.isPaused = false }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7).fill(.black.opacity(0.4)))
    }
}
