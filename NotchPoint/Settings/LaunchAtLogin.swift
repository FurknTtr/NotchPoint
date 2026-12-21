//
//  LaunchAtLogin.swift
//  NotchPoint
//

import Foundation
import ServiceManagement

/// Mac açılınca NotchPoint'i başlatma (giriş öğesi, `SMAppService.mainApp`).
///
/// İzin penceresi çıkmaz: macOS sadece "arka plan öğesi eklendi" bildirimi gösterir ve uygulamayı Sistem Ayarları ›
/// Genel › Giriş Öğeleri'ne koyar. Kullanıcı orada kapattıysa durum "onay gerekiyor" olur; uygulama kendisi geri
/// açamaz, oraya yönlendirir. Asıl bilgi sistemde durur, ayar dosyasına yazılmaz.
@Observable
final class LaunchAtLogin {
    static let shared = LaunchAtLogin()

    private(set) var status: SMAppService.Status = SMAppService.mainApp.status
    /// Son açma/kapama denemesi başarısız olduysa sistemin hata metni.
    private(set) var problem: String?

    private init() {}

    var isEnabled: Bool { status == .enabled }
    var needsApproval: Bool { status == .requiresApproval }

    func refresh() {
        status = SMAppService.mainApp.status
    }

    func setEnabled(_ enabled: Bool) {
        problem = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            problem = error.localizedDescription
        }
        refresh()
    }

    func openLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
