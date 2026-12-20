//
//  DeskFileDrag.swift
//  NotchPoint
//

import AppKit

/// Desk'in içinden bir dosya sürükleniyor mu. Çöp kutusu boşta gizli; sürükleme boyunca görünsün diye tutulur.
@Observable
final class DeskFileDrag {
    static let shared = DeskFileDrag()

    private(set) var isActive = false
    @ObservationIgnored private var task: Task<Void, Never>?

    /// SwiftUI sürüklemenin bittiğini haber vermiyor: farenin sol tuşu bırakılana kadar sürüyor sayılır.
    func begin() {
        isActive = true
        task?.cancel()
        task = Task {
            repeat {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
            } while NSEvent.pressedMouseButtons & 1 != 0
            isActive = false
        }
    }
}
