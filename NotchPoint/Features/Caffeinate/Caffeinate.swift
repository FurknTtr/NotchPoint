//
//  Caffeinate.swift
//  NotchPoint
//

import Foundation
import IOKit.pwr_mgt

/// Mac'i uyanık tutar (Terminal'deki `caffeinate -d` gibi): açıkken ekran ve sistem boşta
/// kalınca uyumaz. Ayrı süreç çalıştırılmaz, sistemden doğrudan "uyuma" kilidi alınır.
/// Kilit uygulamaya bağlıdır; NotchPoint kapanınca (çökse bile) sistem onu kendisi bırakır.
/// Açılışta her zaman kapalı başlar.
@Observable
final class Caffeinate {
    static let shared = Caffeinate()

    private(set) var isOn = false

    @ObservationIgnored private var assertionID: IOPMAssertionID = 0

    private init() {}

    func setOn(_ on: Bool) {
        guard on != isOn else { return }
        if on {
            var id: IOPMAssertionID = 0
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "NotchPoint: Caffeinate" as CFString,
                &id
            )
            guard result == kIOReturnSuccess else { return }
            assertionID = id
        } else {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        isOn = on
    }
}
