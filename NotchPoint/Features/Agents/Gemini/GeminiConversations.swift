//
//  GeminiConversations.swift
//  NotchPoint
//

import Foundation
import SQLite3

/// Gemini'nin sohbet listesi (`~/.gemini/antigravity/conversation_summaries.db`), sadece okunur.
nonisolated enum GeminiConversations {
    static func title(of conversation: String) -> String? {
        value("title", of: conversation)
    }

    /// Alt ajanın üst sohbeti. `agent_name` şart: ajanın açtığını o gösteriyor, kullanıcının çatalında ikisi de boş (ölçüldü).
    static func parent(of conversation: String) -> String? {
        guard value("agent_name", of: conversation) != nil else { return nil }
        return value("parent_conversation_id", of: conversation)
    }

    /// Boş alan `nil`.
    private static func value(_ column: String, of conversation: String) -> String? {
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: ".gemini/antigravity/conversation_summaries.db").path(percentEncoded: false)
        // Yeni kayıtlar `-wal` dosyasında bekler, düz salt okur açış onları da görür. O dosya yokken aynı açış yanına
        // `-wal` ve `-shm` bırakıyor (ölçüldü); `immutable` bırakmaz ve o durumda eksik de okumaz.
        let hasLog = FileManager.default.fileExists(atPath: path + "-wal")
        var link = URLComponents()
        link.scheme = "file"
        link.path = path
        link.queryItems = [hasLog ? URLQueryItem(name: "mode", value: "ro") : URLQueryItem(name: "immutable", value: "1")]
        guard let address = link.string else { return nil }

        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(address, &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(database, 500)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, "SELECT \(column) FROM conversation_summaries WHERE conversation_id = ?", -1, &statement, nil) == SQLITE_OK
        else { return nil }
        // SQLITE_TRANSIENT: yazının kopyasını alsın.
        sqlite3_bind_text(statement, 1, conversation, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        guard sqlite3_step(statement) == SQLITE_ROW, let text = sqlite3_column_text(statement, 0) else { return nil }
        let value = String(cString: text)
        return value.isEmpty ? nil : value
    }
}
