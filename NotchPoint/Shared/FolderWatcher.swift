//
//  FolderWatcher.swift
//  NotchPoint
//

import Foundation

/// Bir klasörü DispatchSource ile canlı izler (polling yok).
/// Klasöre dosya eklenmesi/silinmesi/yeniden adlandırılması olay üretir;
/// olaylar ~1 sn biriktirilip tek bir `onChange` çağrısına dönüştürülür.
final class FolderWatcher {
    var onChange: (() -> Void)?

    private var source: DispatchSourceFileSystemObject?
    private var debounceTask: Task<Void, Never>?
    private let debounceDelay: Duration = .seconds(1)

    func watch(_ url: URL) {
        stop()

        let descriptor = open(url.path(percentEncoded: false), O_EVTONLY)
        guard descriptor >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .delete, .rename],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scheduleChange() }
        }
        source.setCancelHandler {
            close(descriptor)
        }
        source.resume()
        self.source = source
    }

    func stop() {
        debounceTask?.cancel()
        debounceTask = nil
        source?.cancel()
        source = nil
    }

    private func scheduleChange() {
        debounceTask?.cancel()
        debounceTask = Task { [weak self, debounceDelay] in
            try? await Task.sleep(for: debounceDelay)
            guard !Task.isCancelled else { return }
            self?.onChange?()
        }
    }
}
