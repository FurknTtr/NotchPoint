//
//  ClaudeBridge.swift
//  NotchPoint
//

import Foundation

/// Claude Code'un hook sistemine NotchPoint köprüsünü kurar ve kaldırır.
///
/// Kullanıcı geneli hook'lar `~/.claude/settings.json`'ın `hooks` bölümünde; Claude uygulamasının Kod bölümü,
/// terminal ve VS Code eklentisi ortak kullanır. Dosyada sadece betiğimizi çağıran kayıtlara dokunulur,
/// kullanıcının diğer ayarları ve hook'ları korunur. Hiçbir macOS izni gerekmez.
enum ClaudeBridge {
    enum BridgeError: LocalizedError {
        case unreadableSettings

        var errorDescription: String? {
            loc("~/.claude/settings.json okunamadı; dosyaya dokunulmadı.")
        }
    }

    /// `PermissionRequest`: Claude izin sormak üzereyken çalışır; verdiğimiz karar gerçekten geçerlidir. Claude kendi
    /// penceresini de gösterir, önce cevap veren kazanır. Diğerleri sadece haber verir, Claude'u bekletmez (`async`).
    private static let approvalEvent = "PermissionRequest"
    private static let noticeEvents = ["UserPromptSubmit", "PostToolUse", "Stop", "SessionEnd"]

    /// Onay için en uzun bekleme (sn). Cevap gelmezse karar Claude'un kendi penceresinde kalır.
    private static let approvalTimeout = 3600

    private static let scriptName = "claude-hook.sh"
    private static var scriptURL: URL { AppSupport.directory.appending(path: scriptName) }

    /// Ayar dosyası başka yere bağlanmış olabilir (dotfiles); bağlantının kendisi değil, gösterdiği dosya yazılır.
    private static var settingsFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/settings.json").resolvingSymlinksInPath()
    }

    static var isInstalled: Bool {
        guard let settings = try? readSettings(), let hooks = settings["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { ($0 as? [[String: Any]] ?? []).contains { isOurs($0) } }
    }

    static func install() throws {
        var settings = try readSettings()
        var hooks = try removingOurs(from: settings)
        try writeScript()
        for event in [approvalEvent] + noticeEvents {
            hooks[event] = (hooks[event] as? [[String: Any]] ?? []) + [entry(event: event)]
        }
        settings["hooks"] = hooks
        try write(settings)
    }

    static func uninstall() throws {
        var settings = try readSettings()
        if settings["hooks"] != nil {
            let hooks = try removingOurs(from: settings)
            settings["hooks"] = hooks.isEmpty ? nil : hooks
            try write(settings)
        }
        try? FileManager.default.removeItem(at: scriptURL)
    }

    /// Kuruluysa betiği yeniden yazar (NotchPoint'in yeri ya da betik değişmiş olabilir).
    static func refreshScriptIfInstalled() {
        if isInstalled { try? writeScript() }
    }

    // MARK: - settings.json

    private static func entry(event: String) -> [String: Any] {
        var hook: [String: Any] = ["type": "command", "command": command(event: event)]
        if event == approvalEvent {
            hook["timeout"] = approvalTimeout + 10
        } else {
            hook["timeout"] = 10
            hook["async"] = true
        }
        return ["hooks": [hook]]
    }

    /// NotchPoint silinmiş olsa bile Claude takılmasın: betik yoksa sessizce biter, Claude normal davranır.
    private static func command(event: String) -> String {
        "f=\(scriptURL.path.shellQuoted); [ -f \"$f\" ] && exec /bin/sh \"$f\" \(event); exit 0"
    }

    private static func isOurs(_ group: [String: Any]) -> Bool {
        (group["hooks"] as? [[String: Any]] ?? []).contains { isOurHook($0) }
    }

    private static func isOurHook(_ hook: [String: Any]) -> Bool {
        (hook["command"] as? String ?? "").contains("NotchPoint/" + scriptName)
    }

    /// Bizim kayıtlarımız çıkarılmış `hooks` bölümü. Tanımadığımız biçimdeki kayıtlar olduğu gibi kalır.
    private static func removingOurs(from settings: [String: Any]) throws -> [String: Any] {
        guard let value = settings["hooks"] else { return [:] }
        guard var hooks = value as? [String: Any] else { throw BridgeError.unreadableSettings }
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else {
                // Bizim ekleyeceğimiz olay beklenmedik biçimdeyse üzerine yazmayalım.
                if event == approvalEvent || noticeEvents.contains(event) { throw BridgeError.unreadableSettings }
                continue
            }
            let kept = groups.compactMap { group -> [String: Any]? in
                guard isOurs(group) else { return group }
                var group = group
                let others = (group["hooks"] as? [[String: Any]] ?? []).filter { !isOurHook($0) }
                group["hooks"] = others
                return others.isEmpty ? nil : group
            }
            hooks[event] = kept.isEmpty && !groups.isEmpty ? nil : kept
        }
        return hooks
    }

    private static func readSettings() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: settingsFile.path) else { return [:] }
        let data = try Data(contentsOf: settingsFile)
        if data.isEmpty { return [:] }
        guard let settings = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw BridgeError.unreadableSettings
        }
        return settings
    }

    private static func write(_ settings: [String: Any]) throws {
        let manager = FileManager.default
        let permissions = (try? manager.attributesOfItem(atPath: settingsFile.path))?[.posixPermissions]
        try manager.createDirectory(at: settingsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: settingsFile, options: .atomic)
        if let permissions { try? manager.setAttributes([.posixPermissions: permissions], ofItemAtPath: settingsFile.path) }
    }

    // MARK: - Köprü betiği

    /// Olayı NotchPoint'e iletir, varsa cevabını Claude'a verir. NotchPoint kapalıysa çıktı boş kalır: Claude için
    /// "karar yok" demek, kendi penceresinde sorar. Çıkış kodu hep 0 (başka kod Claude'da hata olarak görünür).
    /// Claude hook'tan vazgeçerse `curl` de kapanır, NotchPoint kartı bundan anlayıp kaldırır.
    private static func writeScript() throws {
        let script = """
        #!/bin/sh
        # NotchPoint ↔ Claude Code köprüsü. NotchPoint'te "Bağla" yazar, "Kes" siler.
        body=$(cat)
        printf '%s' "$body" | curl -sf -H 'Expect:' --unix-socket \(AgentSocketServer.socketURL.path.shellQuoted) \\
            --max-time \(approvalTimeout) --data-binary @- "http://localhost/claude/$1?app=$__CFBundleIdentifier&session=$CLAUDE_CODE_HOST_SESSION_ID" 2>/dev/null &
        pid=$!
        trap 'kill $pid 2>/dev/null; exit 0' TERM INT HUP
        wait $pid
        exit 0

        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
    }
}
