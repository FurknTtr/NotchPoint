//
//  ClaudeBridge.swift
//  NotchPoint
//

import Foundation

/// Claude Code'un hook sistemine NotchPoint köprüsünü kurar ve kaldırır.
///
/// Kullanıcı geneli hook'lar `~/.claude/settings.json`'ın `hooks` bölümünde; Claude uygulamasının Kod bölümü,
/// terminal ve VS Code eklentisi ortak kullanır. Hiçbir macOS izni gerekmez.
enum ClaudeBridge {
    private static let file = HookSettingsFile(relativePath: ".claude/settings.json", scriptName: "claude-hook.sh")

    /// `PermissionRequest`: Claude izin sormak üzereyken çalışır; verdiğimiz karar gerçekten geçerlidir. Claude kendi
    /// penceresini de gösterir, önce cevap veren kazanır. Diğerleri sadece haber verir, Claude'u bekletmez (`async`).
    private static let approvalEvent = "PermissionRequest"
    private static let noticeEvents = ["UserPromptSubmit", "PostToolUse", "Stop", "SessionEnd"]

    /// Onay için en uzun bekleme (sn). Cevap gelmezse karar Claude'un kendi penceresinde kalır.
    private static let approvalTimeout = 3600

    static var isInstalled: Bool { file.isInstalled }

    static func install() throws {
        let approval: (String, [String: Any]) = (approvalEvent, ["timeout": approvalTimeout + 10])
        try file.install([approval] + noticeEvents.map { ($0, ["timeout": 10, "async": true]) }, script: script)
    }

    static func uninstall() throws {
        try file.uninstall()
    }

    /// Kuruluysa betiği yeniden yazar (NotchPoint'in yeri ya da betik değişmiş olabilir).
    static func refreshScriptIfInstalled() {
        if isInstalled { try? file.writeScript(script) }
    }

    /// Olayı NotchPoint'e iletir, varsa cevabını Claude'a verir. NotchPoint kapalıysa çıktı boş kalır: Claude için
    /// "karar yok" demek, kendi penceresinde sorar. Çıkış kodu hep 0 (başka kod Claude'da hata olarak görünür).
    /// Claude hook'tan vazgeçerse `curl` de kapanır, NotchPoint kartı bundan anlayıp kaldırır.
    private static var script: String {
        """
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
    }
}
