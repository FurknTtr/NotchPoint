//
//  PanelHold.swift
//  NotchPoint
//

import Foundation

/// İmleç dışarı çıksa bile panelin açık kalması gereken durumlar.
/// Ör. çeviri dil paketi indirilirken macOS kendi onay penceresini açar; imleç oraya
/// gidince panel kapanırsa çeviri yarıda kalırdı.
enum PanelHold {
    private static var reasons: Set<String> = []

    static var isActive: Bool { !reasons.isEmpty }

    /// Verilen dışında bir sebep var mı.
    static func isActive(besides reason: String) -> Bool { reasons.contains { $0 != reason } }

    static func hold(_ reason: String) {
        reasons.insert(reason)
    }

    static func release(_ reason: String) {
        reasons.remove(reason)
    }

    /// Paneli imleç üstündeyken de hemen kapatır: basılan şey kişiyi başka bir uygulamaya götürüyorsa.
    static func closeNow() { onCloseNow?() }

    /// `NotchWindowController` dinler.
    static var onCloseNow: (() -> Void)?
}
