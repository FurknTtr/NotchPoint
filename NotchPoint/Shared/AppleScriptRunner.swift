//
//  AppleScriptRunner.swift
//  NotchPoint
//

import AppKit

/// AppleScript çalıştırır. İlk kullanımda macOS "NotchPoint, X'i kontrol etmek istiyor"
/// diye bir kez izin sorar (Sistem Ayarları › Gizlilik › Otomasyon).
///
/// Betikler tek bir arka plan kuyruğunda, sırayla çalışır: hedef uygulama takılırsa (en fazla
/// 2 sn) arayüz donmaz. Eskiden ana iş parçacığında çalışıyordu.
enum AppleScriptRunner {
    nonisolated enum Failure: Sendable {
        /// Kullanıcı Otomasyon iznini vermedi (-1743).
        case notAuthorized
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

    /// Hedef uygulama bu süre içinde cevap vermezse vazgeçilir. Normalde cevap milisaniyeler içinde
    /// gelir; bu sadece uygulama donmuşken kuyruğun 2 dakika tıkanmasını önleyen bir sigorta
    /// (AppleScript'in varsayılan bekleme süresi 2 dakika).
    private static let timeoutSeconds = 2

    /// Hata olursa `nil`; ayrıntı `lastFailure`'da.
    @discardableResult
    static func run(_ source: String) async -> Output? {
        let wrapped = "with timeout of \(timeoutSeconds) seconds\n\(source)\nend timeout"
        let (output, failure) = await ScriptQueue.shared.execute(wrapped)
        lastFailure = failure
        return output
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

    func execute(_ source: String) -> (AppleScriptRunner.Output?, AppleScriptRunner.Failure?) {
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
}
