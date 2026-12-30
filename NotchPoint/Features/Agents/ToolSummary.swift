//
//  ToolSummary.swift
//  NotchPoint
//

import Foundation

/// Özel başlığı olmayan bir aracın (ör. MCP) izin isteği, okunur hâliyle. Dar yerde (satır, sol kart) aracın adı ve isteği en
/// iyi anlatan tek değer; okuma görünümünde bütün bilgiler. Sadece görünüş: işin bitip bitmediği `AgentStep.target`'tan
/// anlaşılır.
struct ToolSummary {
    struct Field {
        let name: String
        let value: String
        /// Uygulamanın kendi alanı (`_` ile başlar): gizlenmez, sonda soluk durur.
        let isInternal: Bool
    }

    let name: String
    /// MCP sunucusu; yerleşik araçta `nil`.
    let server: String?
    /// `mode: auto`; gösterilecek değer yoksa `nil`.
    let value: String?
    /// İsteğin tamamı: önce en anlatan değer, iç alanlar en sonda.
    let fields: [Field]

    init(tool: String, input: [String: Any]) {
        // `mcp__<sunucu>__<araç>`
        let parts = tool.components(separatedBy: "__")
        let isMCP = parts.count > 2 && parts[0] == "mcp"
        server = isMCP ? Self.words(parts[1]) : nil
        let words = Self.words(isMCP ? parts.dropFirst(2).joined(separator: "_") : tool)
        name = words.prefix(1).uppercased() + words.dropFirst()

        // Eşitlikte adı kısa olan: `mode`, `current_mode`'dan önce.
        let sorted = input.map { (rank: Self.rank(key: $0.key, raw: $0.value), key: $0.key, raw: $0.value) }
            .sorted { ($0.rank, $0.key.count, $0.key) < ($1.rank, $1.key.count, $1.key) }
        value = sorted.first { $0.rank < Self.unreadable }
            .map { "\($0.key): " + (Self.text($0.raw) ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let fields = sorted.flatMap { Self.fields([$0.key], $0.raw) }
        self.fields = fields.filter { !$0.isInternal } + fields.filter(\.isInternal)
    }

    /// Alt çizgisiz.
    private static func words(_ text: String) -> String {
        text.split(separator: "_").joined(separator: " ")
    }

    // MARK: - Bütün bilgiler

    /// İç içe değer kendi alanlarına açılır (`options › 1 › label`); düz liste alt alta tek değerdir. Hiçbir şey atılmaz.
    private static func fields(_ path: [String], _ raw: Any) -> [Field] {
        if let object = raw as? [String: Any], !object.isEmpty {
            return object.sorted { $0.key < $1.key }.flatMap { fields(path + [$0.key], $0.value) }
        }
        if let list = raw as? [Any], !list.isEmpty {
            let texts = list.compactMap { text($0) }
            if texts.count < list.count {
                return list.enumerated().flatMap { fields(path + ["\($0.offset + 1)"], $0.element) }
            }
            return [field(path, texts.joined(separator: "\n"))]
        }
        return [field(path, text(raw) ?? "")]
    }

    private static func field(_ path: [String], _ value: String) -> Field {
        let name = path.map { words($0).isEmpty ? $0 : words($0) }.joined(separator: " › ")
        return Field(name: name, value: value.isEmpty ? "—" : value, isInternal: path.contains { $0.hasPrefix("_") })
    }

    /// Yazı, sayı, açık/kapalı ya da boş (`null`); liste ve nesne `nil`.
    private static func text(_ raw: Any) -> String? {
        switch raw {
        case let text as String: text
        case let number as NSNumber:
            CFGetTypeID(number) == CFBooleanGetTypeID() ? (number.boolValue ? "true" : "false") : number.stringValue
        case is NSNull: "null"
        default: nil
        }
    }

    // MARK: - Tek değer

    /// Bundan sonrası tek satırda bir şey anlatmaz: liste, nesne, boş değer, iç alan.
    private static let unreadable = 4

    /// Kısa yazı, sonra sayı ve açık/kapalı, sonra uzun metin, en son kimlik.
    private static func rank(key: String, raw: Any) -> Int {
        if key.hasPrefix("_") || raw is NSNull { return unreadable }
        guard let raw = raw as? String else { return raw is NSNumber ? 1 : unreadable }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return unreadable }
        if isIdentifier(key: key, text: text) { return 3 }
        return text.count <= 60 && !text.contains(where: \.isNewline) ? 0 : 2
    }

    private static func isIdentifier(key: String, text: String) -> Bool {
        if key.lowercased() == "id" || key.hasSuffix("_id") || key.hasSuffix("Id") || key.hasSuffix("ID") { return true }
        // Boşluksuz, uzun, içinde rakam olan ve yol ya da adres olmayan: rastgele üretilmiş.
        return text.count >= 20 && !text.contains(where: { $0.isWhitespace || "/.".contains($0) }) && text.contains(where: \.isNumber)
    }
}
