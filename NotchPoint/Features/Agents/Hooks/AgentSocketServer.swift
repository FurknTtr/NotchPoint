//
//  AgentSocketServer.swift
//  NotchPoint
//

import Foundation
import Network

/// Ajanların hook betiklerinin NotchPoint'e ulaştığı yerel soket (Unix domain socket). Betik `curl --unix-socket`
/// ile tek bir HTTP isteği atar ve cevabı bekler (onayda kullanıcı düğmeye basana kadar). Ağdan erişilemez;
/// dosya yalnızca bu kullanıcıya açık (0600).
final class AgentSocketServer {
    static var socketURL: URL { AppSupport.directory.appending(path: "agents.sock") }

    private let handler: (AgentSocketRequest) -> Void
    private var listener: NWListener?
    /// Cevap bekleyen istekler. Burada tutulmazsa istek hemen bellekten siliniyor, betik cevapsız kalıyordu.
    private var active: [ObjectIdentifier: AgentSocketRequest] = [:]

    init(handler: @escaping (AgentSocketRequest) -> Void) {
        self.handler = handler
    }

    func start() {
        let path = Self.socketURL.path
        // Önceki çalışmadan kalan soket dosyası bağlanmayı engeller.
        unlink(path)
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .unix(path: path)
        guard let listener = try? NWListener(using: parameters) else { return }
        listener.stateUpdateHandler = { state in
            if case .ready = state { chmod(path, 0o600) }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.accept(connection) }
        }
        listener.start(queue: .main)
        self.listener = listener
    }

    private func accept(_ connection: NWConnection) {
        let request = AgentSocketRequest(connection: connection)
        let id = ObjectIdentifier(request)
        active[id] = request
        request.onReceived = { [weak self, unowned request] in self?.handler(request) }
        request.onFinished = { [weak self] in self?.active[id] = nil }
        request.start()
    }
}

/// Betikten gelen tek istek. Gövde gelince `onReceived`; cevap `reply` ile bir kez yazılır, sonra bağlantı kapanır.
final class AgentSocketRequest {
    /// İstek yolu, ör. `/antigravity/PreToolUse`.
    private(set) var path = ""
    private(set) var body = Data()

    var onReceived: (() -> Void)?
    /// Cevap yazılmadan betik bağlantıyı kapattı (Antigravity hook'u iptal etti veya zaman aşımı).
    var onDisconnect: (() -> Void)?
    /// Bağlantı kapandı (cevaptan sonra ya da betik vazgeçince).
    var onFinished: (() -> Void)?

    private let connection: NWConnection
    private var buffer = Data()
    private var didReceive = false
    private var didReply = false
    private static let maxSize = 8 << 20

    init(connection: NWConnection) {
        self.connection = connection
    }

    func start() {
        connection.start(queue: .main)
        receive()
    }

    func reply(_ json: Data) {
        guard !didReply else { return }
        didReply = true
        let head = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(json.count)\r\nConnection: close\r\n\r\n"
        let connection = connection
        connection.send(content: Data(head.utf8) + json, completion: .contentProcessed { _ in connection.cancel() })
    }

    /// İstek tamamlandıktan sonra da okumaya devam edilir: betik kapanınca okuma biter, böylece fark edilir.
    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let data { self.buffer.append(data) }
                if !self.didReceive, self.parse() {
                    self.didReceive = true
                    self.onReceived?()
                }
                if isComplete || error != nil || self.buffer.count > Self.maxSize {
                    self.closedByClient()
                } else {
                    self.receive()
                }
            }
        }
    }

    private func closedByClient() {
        if !didReply {
            didReply = true
            onDisconnect?()
        }
        onDisconnect = nil
        connection.cancel()
        onFinished?()
        onFinished = nil
    }

    /// En basit HTTP: başlıklar + `Content-Length` kadar gövde. `true`: istek tamam.
    private func parse() -> Bool {
        guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else { return false }
        let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
        let lines = head.components(separatedBy: "\r\n")
        let length = lines.dropFirst().compactMap { line -> Int? in
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, parts[0].lowercased() == "content-length" else { return nil }
            return Int(parts[1].trimmingCharacters(in: .whitespaces))
        }.first ?? 0
        guard buffer.count - end.upperBound >= length else { return false }
        path = lines.first?.split(separator: " ").dropFirst().first.map(String.init) ?? ""
        body = buffer.subdata(in: end.upperBound..<(end.upperBound + length))
        return true
    }
}

extension String {
    /// Kabuk için tek tırnaklı metin (köprü betiklerinde; yolda boşluk var: "Application Support").
    var shellQuoted: String {
        "'" + replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
