//
//  HookSettingsFile.swift
//  NotchPoint
//

import Foundation

/// Claude Code ve Codex'in hook ayar dosyası (ikisi de aynı biçimi kullanıyor: `hooks` › olay › grup › hook).
/// Dosyada sadece kendi betiğimizi çağıran kayıtlara dokunulur, kullanıcının diğer ayarları ve hook'ları korunur.
struct HookSettingsFile {
    struct UnreadableError: LocalizedError {
        let path: String
        var errorDescription: String? { loc("\(path) okunamadı; dosyaya dokunulmadı.") }
    }

    /// Ev klasörüne göre yer (".claude/settings.json").
    let relativePath: String
    /// Uygulama destek klasöründeki köprü betiği; kayıtlarımız bununla tanınır.
    let scriptName: String

    var scriptURL: URL { AppSupport.directory.appending(path: scriptName) }

    /// Ayar dosyası başka yere bağlanmış olabilir (dotfiles); bağlantının kendisi değil, gösterdiği dosya yazılır.
    private var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: relativePath).resolvingSymlinksInPath()
    }

    private var unreadable: UnreadableError { UnreadableError(path: "~/" + relativePath) }

    var isInstalled: Bool {
        guard let settings = try? read(), let hooks = settings["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { ($0 as? [[String: Any]] ?? []).contains { isOurs($0) } }
    }

    /// Kayıtlarımızın bulunduğu olaylar.
    var installedEvents: Set<String> {
        guard let settings = try? read(), let hooks = settings["hooks"] as? [String: Any] else { return [] }
        return Set(hooks.filter { ($0.value as? [[String: Any]] ?? []).contains { isOurs($0) } }.keys)
    }

    /// Kayıtlarımızın dosyadaki yeri: olay, kaçıncı grup, gruptaki kaçıncı hook.
    var installedPositions: [(event: String, group: Int, hook: Int)] {
        guard let settings = try? read(), let hooks = settings["hooks"] as? [String: Any] else { return [] }
        return hooks.flatMap { event, value in
            (value as? [[String: Any]] ?? []).enumerated().flatMap { group, content in
                (content["hooks"] as? [[String: Any]] ?? []).enumerated()
                    .filter { isOurHook($0.element) }
                    .map { (event, group, $0.offset) }
            }
        }
    }

    /// `ours`: olay adı → hook kaydı (`command` burada eklenir). Kayıttaki `matcher` gruba yazılır.
    func install(_ ours: [(event: String, hook: [String: Any])], script: String) throws {
        var settings = try read()
        var hooks = try removingOurs(from: settings, events: ours.map(\.event))
        try writeScript(script)
        for (event, hook) in ours {
            var hook = hook
            let matcher = hook.removeValue(forKey: "matcher")
            hook["type"] = "command"
            hook["command"] = command(event: event)
            var group: [String: Any] = ["hooks": [hook]]
            group["matcher"] = matcher
            hooks[event] = (hooks[event] as? [[String: Any]] ?? []) + [group]
        }
        settings["hooks"] = hooks
        try write(settings)
    }

    /// `removesEmptyFile`: dosyada bizimkilerden başka bir şey kalmadıysa dosya da silinir.
    func uninstall(removesEmptyFile: Bool = false) throws {
        var settings = try read()
        if settings["hooks"] != nil {
            let hooks = try removingOurs(from: settings, events: [])
            settings["hooks"] = hooks.isEmpty ? nil : hooks
            if settings.isEmpty, removesEmptyFile {
                try FileManager.default.removeItem(at: fileURL)
            } else {
                try write(settings)
            }
        }
        try? FileManager.default.removeItem(at: scriptURL)
    }

    func writeScript(_ script: String) throws {
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
    }

    /// NotchPoint silinmiş olsa bile ajan takılmasın: betik yoksa sessizce biter, ajan normal davranır.
    private func command(event: String) -> String {
        "f=\(scriptURL.path.shellQuoted); [ -f \"$f\" ] && exec /bin/sh \"$f\" \(event); exit 0"
    }

    private func isOurs(_ group: [String: Any]) -> Bool {
        (group["hooks"] as? [[String: Any]] ?? []).contains { isOurHook($0) }
    }

    /// Sadece **bu** uygulamanın betiğini çağıran kayıt bizimdir: başka kimlikle derlenmiş bir deneme kopyası
    /// (`NotchPoint-firstrun/…`) gerçek kurulumun kaydını kendisinin sanmaz, "bağlı" görünmez ve ona dokunmaz.
    private func isOurHook(_ hook: [String: Any]) -> Bool {
        (hook["command"] as? String ?? "").contains(scriptURL.path)
    }

    /// Bizim kayıtlarımız çıkarılmış `hooks` bölümü. Tanımadığımız biçimdeki kayıtlar olduğu gibi kalır;
    /// `events` (ekleyeceğimiz olaylar) beklenmedik biçimdeyse üzerine yazılmaz, hata verilir.
    private func removingOurs(from settings: [String: Any], events: [String]) throws -> [String: Any] {
        guard let value = settings["hooks"] else { return [:] }
        guard var hooks = value as? [String: Any] else { throw unreadable }
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else {
                if events.contains(event) { throw unreadable }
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

    private func read() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [:] }
        let data = try Data(contentsOf: fileURL)
        if data.isEmpty { return [:] }
        guard let settings = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw unreadable }
        return settings
    }

    private func write(_ settings: [String: Any]) throws {
        let manager = FileManager.default
        let permissions = (try? manager.attributesOfItem(atPath: fileURL.path))?[.posixPermissions]
        try manager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: fileURL, options: .atomic)
        if let permissions { try? manager.setAttributes([.posixPermissions: permissions], ofItemAtPath: fileURL.path) }
    }
}
