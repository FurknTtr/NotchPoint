//
//  CodexBridge.swift
//  NotchPoint
//

import Foundation

/// Codex'in (ChatGPT uygulaması ve terminal) hook sistemine NotchPoint köprüsünü kurar ve kaldırır:
/// `~/.codex/hooks.json`, biçimi Claude Code'unkiyle aynı. Hiçbir macOS izni gerekmez.
///
/// Claude'dan farkı: Codex yeni ya da **değişmiş** bir hook'u kullanıcı Codex'in kendisinde (Ayarlar › Hooks)
/// onaylayana kadar çalıştırmaz. Bu yüzden kayıtlar (olaylar, süreler, komut) sabit tutulur; davranış betikte ve
/// NotchPoint'te değişir.
enum CodexBridge {
    private static let file = HookSettingsFile(relativePath: ".codex/hooks.json", scriptName: "codex-hook.sh")

    /// Codex'in hook'u beklediği en uzun süre (sn); asıl bekleme süresine NotchPoint karar verir.
    private static let approvalTimeout = 600

    /// `PermissionRequest` Codex'in kendi sorusundan önce çalışır ve cevap gelene dek Codex'i bekletir.
    /// `PreToolUse`: ChatGPT uygulaması izinleri (ve soruları) çoğunlukla kendi araçlarıyla soruyor, onlar için
    /// `PermissionRequest` çalışmıyor (ölçüldü); araç başlarken haber alınır.
    /// `Interrupt` ve `SessionEnd` için Codex en çok 3 sn tanıyor. Diğerleri arka planda haber verir.
    private static let hooks: [(event: String, hook: [String: Any])] = [
        ("PermissionRequest", ["timeout": approvalTimeout]),
        ("PreToolUse", ["timeout": 10, "async": true, "matcher": "^request_(permissions|user_input.*)$"]),
        ("UserPromptSubmit", ["timeout": 10, "async": true]),
        ("PostToolUse", ["timeout": 10, "async": true]),
        ("Stop", ["timeout": 10, "async": true]),
        ("Interrupt", ["timeout": 3]),
        ("SessionEnd", ["timeout": 3]),
    ]

    static var isInstalled: Bool { file.isInstalled }

    /// Kullanıcı hook'larımızın hepsini Codex'te onaylamış mı. Codex onayı `~/.codex/config.toml`'a hook başına yazar:
    /// `[hooks.state."…/.codex/hooks.json:permission_request:0:0"]`, altında `trusted_hash`. Dosya sadece okunur.
    /// Kayıt biçimi değişirse `false` döner; o zaman onay ilk olay gelince anlaşılır (`handleCodex`).
    static var isApproved: Bool {
        let config = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/config.toml")
        guard let text = try? String(contentsOf: config, encoding: .utf8) else { return false }
        let positions = file.installedPositions
        return !positions.isEmpty && positions.allSatisfy { position in
            // "PermissionRequest" → "permission_request"
            let event = position.event.reduce(into: "") { $0 += $1.isUppercase && !$0.isEmpty ? "_\($1)" : "\($1)" }.lowercased()
            let header = "/.codex/hooks.json:\(event):\(position.group):\(position.hook)\"]"
            guard let start = text.range(of: header)?.upperBound else { return false }
            let section = text[start...].prefix(upTo: text[start...].range(of: "\n[")?.lowerBound ?? text.endIndex)
            return section.contains("trusted_hash") && !section.contains("enabled = false")
        }
    }

    static func install() throws {
        try file.install(hooks, script: script)
    }

    static func uninstall() throws {
        try file.uninstall(removesEmptyFile: true)
    }

    /// Kuruluysa betiği yeniden yazar (betik değişmiş olabilir). Kayıtlara ancak sonradan eklenen bir olay eksikse
    /// dokunulur; eskileri aynı kaldığı için Codex sadece yeniyi onaylatır.
    static func refreshIfInstalled() {
        guard isInstalled else { return }
        if file.installedEvents.isSuperset(of: hooks.map(\.event)) {
            try? file.writeScript(script)
        } else {
            try? install()
        }
    }

    /// Olayı NotchPoint'e iletir, varsa cevabını Codex'e verir. NotchPoint kapalıysa çıktı boş kalır: "karar yok",
    /// Codex kendi akışıyla devam eder.
    private static var script: String {
        """
        #!/bin/sh
        # NotchPoint ↔ Codex köprüsü. NotchPoint'te "Bağla" yazar, "Kes" siler.
        body=$(cat)
        printf '%s' "$body" | curl -sf -H 'Expect:' --unix-socket \(AgentSocketServer.socketURL.path.shellQuoted) \\
            --max-time \(approvalTimeout - 10) --data-binary @- "http://localhost/codex/$1" 2>/dev/null &
        pid=$!
        trap 'kill $pid 2>/dev/null; exit 0' TERM INT HUP
        wait $pid
        exit 0

        """
    }
}
