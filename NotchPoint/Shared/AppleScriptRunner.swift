//
//  AppleScriptRunner.swift
//  NotchPoint
//

import AppKit

/// AppleScript çalıştırır. İlk kullanımda macOS "NotchPoint, X'i kontrol etmek istiyor"
/// diye bir kez izin sorar (Sistem Ayarları › Gizlilik › Otomasyon).
///
/// İzin hiç sorulmadıysa betik çalıştırılmaz (`needsPermission`): betiğin 2 sn sınırı izin penceresini de
/// kapatıyordu (kullanıcı cevap veremeden pencere kayboluyordu). İzin `requestPermission` ile, zaman sınırı
/// olmadan ve anlamlı bir anda (Müzik sekmesi açılınca) sorulur.
///
/// Betikler tek bir arka plan kuyruğunda, sırayla çalışır: hedef uygulama takılırsa (en fazla
/// 2 sn) arayüz donmaz. Eskiden ana iş parçacığında çalışıyordu.
enum AppleScriptRunner {
    nonisolated enum Failure: Sendable {
        /// Kullanıcı Otomasyon iznini vermedi (-1743).
        case notAuthorized
        /// İzin henüz sorulmadı (-1744).
        case needsPermission
        case other
    }

    /// Betiğin sonucu (NSAppleEventDescriptor iş parçacıkları arasında taşınamadığı için kopyası).
    nonisolated struct Output: Sendable {
        let stringValue: String?
        let doubleValue: Double
        let booleanValue: Bool
        let data: Data
    }

    /// Son betik hata verdiyse nedeni (ana aktörde, her betikten sonra güncellenir).
    private(set) static var lastFailure: Failure?
    /// Son hatanın hedef uygulaması ("Spotify", "Music").
    private(set) static var lastFailureApp: String?

    /// Betiklerin hedeflediği uygulamalar (izin bunlara göre sorulur).
    nonisolated static let bundleIDs = ["Spotify": "com.spotify.client", "Music": "com.apple.Music"]

    /// Hedef uygulama bu süre içinde cevap vermezse vazgeçilir. Normalde cevap milisaniyeler içinde
    /// gelir; bu sadece uygulama donmuşken kuyruğun 2 dakika tıkanmasını önleyen bir sigorta
    /// (AppleScript'in varsayılan bekleme süresi 2 dakika).
    private static let timeoutSeconds = 2

    /// Hata olursa `nil`; ayrıntı `lastFailure`'da.
    @discardableResult
    static func run(_ source: String) async -> Output? {
        let wrapped = "with timeout of \(timeoutSeconds) seconds\n\(source)\nend timeout"
        let target = targetApp(of: source)
        let (output, failure) = await ScriptQueue.shared.execute(wrapped, target: target.flatMap { bundleIDs[$0] })
        lastFailure = failure
        lastFailureApp = failure == nil ? nil : target
        return output
    }

    /// İzin penceresini açar ve cevabı bekler (zaman sınırı yok). Verildiyse `true`.
    static func requestPermission(app: String) async -> Bool {
        guard let bundleID = bundleIDs[app] else { return false }
        return await ScriptQueue.shared.requestPermission(bundleID)
    }

    private static func targetApp(of source: String) -> String? {
        source.firstMatch(of: /tell application "([^"]+)"/).map { String($0.1) }
    }

    /// Uygulama açık mı? AppleScript kapalı uygulamayı kendiliğinden açar; önce buna bakılır.
    static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }
}

/// Bütün betiklerin çalıştığı tek seri kuyruk: NSAppleScript aynı anda birden çok yerden
/// kullanılmaz, ana iş parçacığı da beklemez.
private actor ScriptQueue {
    static let shared = ScriptQueue()

    private let queue = DispatchSerialQueue(label: "com.furkn.NotchPoint.applescript", qos: .userInitiated)

    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    /// İzni sorulmuş (verilmiş ya da reddedilmiş) uygulamalar; bunlar için bir daha bakılmaz.
    private var decided: Set<String> = []

    func execute(_ source: String, target: String?) -> (AppleScriptRunner.Output?, AppleScriptRunner.Failure?) {
        if let target, !decided.contains(target) {
            switch permission(target, ask: false) {
            case noErr: decided.insert(target)
            case OSStatus(errAEEventNotPermitted): decided.insert(target); return (nil, .notAuthorized)
            case OSStatus(errAEEventWouldRequireUserConsent): return (nil, .needsPermission)
            default: break  // Uygulama kapalı vb.: betik kendi hatasını verir.
            }
        }
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            let failure: AppleScriptRunner.Failure = (error[NSAppleScript.errorNumber] as? Int) == -1743 ? .notAuthorized : .other
            return (nil, failure)
        }
        guard let result else { return (nil, .other) }
        let output = AppleScriptRunner.Output(
            stringValue: result.stringValue,
            doubleValue: result.doubleValue,
            booleanValue: result.booleanValue,
            data: result.data
        )
        return (output, nil)
    }

    /// Kuyrukta çalışır: pencere açıkken başka betik araya girmez. Cevap gelene kadar bekler.
    func requestPermission(_ bundleID: String) -> Bool {
        let status = permission(bundleID, ask: true)
        if status == noErr || status == OSStatus(errAEEventNotPermitted) { decided.insert(bundleID) }
        return status == noErr
    }

    private func permission(_ bundleID: String, ask: Bool) -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { return OSStatus(procNotFound) }
        return AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, ask)
    }
}
