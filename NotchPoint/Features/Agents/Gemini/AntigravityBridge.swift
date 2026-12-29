//
//  AntigravityBridge.swift
//  NotchPoint
//

import Foundation

/// Antigravity'nin hook sistemine NotchPoint köprüsünü kurar ve kaldırır.
///
/// Antigravity kullanıcı geneli hook'ları `~/.gemini/config/hooks.json`'dan okur (Gemini uygulaması, terminal ve
/// IDE ortak; Gemini uygulamasında yeni konuşmada devreye girdiği ölçüldü). Bu dosyada sadece kendi anahtarımıza
/// dokunulur, kullanıcının başka hook'ları korunur.
///
/// Ölçülen önemli davranış: `PreToolUse` hook'u `{}` dönerse Antigravity aracı **reddediyor** (belgede "hata olursa
/// devam eder" yazsa da). Bu yüzden betik her durumda açık bir karar döner.
enum AntigravityBridge {
    private static let hookKey = "notchpoint"

    /// Onay sorulan araçlar: komut çalıştırma ve dosya değiştirme/silme. Okuma ve arama araçlarına karışılmaz
    /// (hook hiç çalışmaz, Antigravity kendi bildiği gibi devam eder). `run_command` ve `write_file` ölçüldü;
    /// diğer adlar Antigravity'nin içinden okundu, denenmedi.
    private static let gatedTools = [
        "run_command", "send_command_input",
        "write_file", "write_to_file", "edit_file", "replace_file_content", "multi_replace_file_content",
        "delete_file", "delete_directory",
        "ask_question",
    ]

    /// Onay için en uzun bekleme (sn). Bu sürede cevap gelmezse betik kararı Antigravity'ye bırakır ("ask").
    private static let approvalTimeout = 3600

    private static let file = JSONSettingsFile(relativePath: ".gemini/config/hooks.json")

    private static var scriptURL: URL { AppSupport.directory.appending(path: "antigravity-hook.sh") }

    /// Kayıt bu uygulamanın betiğini çağırıyorsa bağlı (deneme kopyası gerçek kurulumun kaydını kendisinin sanmaz).
    static var isInstalled: Bool {
        guard let current = (try? file.read())?[hookKey] else { return false }
        return callsOurScript(current)
    }

    /// Kaydın içindeki komutlardan biri bu uygulamanın betik yolunu içeriyor mu.
    private static func callsOurScript(_ value: Any) -> Bool {
        switch value {
        case let text as String: text.contains(scriptURL.path)
        case let dictionary as [String: Any]: dictionary.values.contains { callsOurScript($0) }
        case let array as [Any]: array.contains { callsOurScript($0) }
        default: false
        }
    }

    static func install() throws {
        var hooks = try file.read()
        try writeScript()
        hooks[hookKey] = entry
        try file.write(hooks)
    }

    static func uninstall() throws {
        if file.exists {
            var hooks = try file.read()
            hooks[hookKey] = nil
            if hooks.isEmpty {
                try file.remove()
            } else {
                try file.write(hooks)
            }
        }
        try? FileManager.default.removeItem(at: scriptURL)
    }

    /// Kuruluysa betiği ve kendi kaydımızı tazeler (NotchPoint'in yeri ya da dinlediği araçlar değişmiş olabilir).
    /// Kayıt başka bir NotchPoint'e (ör. deneme kopyası ya da gerçek kurulum) aitse dokunulmaz; sadece "Bağla" ile alınır.
    static func refreshIfInstalled() {
        guard var hooks = try? file.read(), let current = hooks[hookKey] as? [String: Any],
              callsOurScript(current) else { return }
        try? writeScript()
        if !NSDictionary(dictionary: current).isEqual(to: entry) {
            hooks[hookKey] = entry
            try? file.write(hooks)
        }
    }

    // MARK: - hooks.json

    private static var entry: [String: Any] {
        [
            "PreToolUse": [[
                "matcher": "^(" + gatedTools.joined(separator: "|") + ")$",
                "hooks": [["type": "command", "command": command(event: "PreToolUse"), "timeout": approvalTimeout + 10]],
            ]],
            // İş bitince haber: sorusu Gemini'de cevaplandıysa karttan kalksın.
            "PostToolUse": [[
                "matcher": "^(" + gatedTools.joined(separator: "|") + ")$",
                "hooks": [["type": "command", "command": command(event: "PostToolUse"), "timeout": 10]],
            ]],
            "Stop": [["type": "command", "command": command(event: "Stop"), "timeout": 10]],
        ]
    }

    /// NotchPoint silinmiş olsa bile Antigravity takılmasın: betik yoksa karar Antigravity'ye bırakılır.
    private static func command(event: String) -> String {
        let fallback = event == "PreToolUse" ? #"{"decision":"ask"}"# : "{}"
        return "f=\(scriptURL.path.shellQuoted); if [ -f \"$f\" ]; then /bin/sh \"$f\" \(event); else printf '%s' '\(fallback)'; fi"
    }

    // MARK: - Köprü betiği

    /// Olayı NotchPoint'e iletir, cevabını Antigravity'ye verir. NotchPoint kapalıysa ya da cevap gelmezse
    /// onayda karar Antigravity'ye kalır ("ask": kendi penceresinde sorar), diğer olaylarda boş cevap.
    private static func writeScript() throws {
        let script = """
        #!/bin/sh
        # NotchPoint ↔ Antigravity köprüsü. NotchPoint'te "Bağla" yazar, "Kes" siler.
        out=$(curl -sf -H 'Expect:' --unix-socket \(AgentSocketServer.socketURL.path.shellQuoted) \\
            --max-time \(approvalTimeout) --data-binary @- "http://localhost/antigravity/$1" 2>/dev/null)
        if [ -n "$out" ]; then printf '%s' "$out"; exit 0; fi
        if [ "$1" = "PreToolUse" ]; then printf '%s' '{"decision":"ask"}'; else printf '%s' '{}'; fi

        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
    }
}
