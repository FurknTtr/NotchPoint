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
