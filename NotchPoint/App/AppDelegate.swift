//
//  AppDelegate.swift
//  NotchPoint
//

import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var notchController: NotchWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = NotchWindowController()
        controller.start()
        notchController = controller

        // Pano panel kapalıyken de izlenir.
        ClipboardMonitor.shared.start()
        // Çalan şarkı da (kapalı çentikteki gösterge için).
        NowPlaying.shared.start()
    }
}
