//
//  AppleScriptRunner.swift
//  NotchPoint
//

import AppKit

/// AppleScript çalıştırır. İlk kullanımda macOS "NotchPoint, X'i kontrol etmek istiyor"
/// diye bir kez izin sorar (Sistem Ayarları › Gizlilik › Otomasyon).
enum AppleScriptRunner {
    enum Failure {
        /// Kullanıcı Otomasyon iznini vermedi (-1743).
        case notAuthorized
        case other
    }

    /// Hata olursa `nil`; ayrıntı `lastFailure`'da.
    private(set) static var lastFailure: Failure?

    /// Hedef uygulama bu süre içinde cevap vermezse vazgeçilir. Normalde cevap milisaniyeler içinde
    /// gelir; bu sadece uygulama donmuşken NotchPoint'in de donmasını önleyen bir sigorta
    /// (AppleScript'in varsayılan bekleme süresi 2 dakika).
    private static let timeoutSeconds = 2

    @discardableResult
    static func run(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let wrapped = "with timeout of \(timeoutSeconds) seconds\n\(source)\nend timeout"
        let result = NSAppleScript(source: wrapped)?.executeAndReturnError(&error)
        if let error {
            lastFailure = (error[NSAppleScript.errorNumber] as? Int) == -1743 ? .notAuthorized : .other
            return nil
        }
        lastFailure = nil
        return result
    }

    /// Uygulama açık mı? AppleScript kapalı uygulamayı kendiliğinden açar; önce buna bakılır.
    static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }
}
