//
//  SpotifyAuth.swift
//  NotchPoint
//

import CryptoKit
import Foundation
import Security

/// Spotify Web API girişi (OAuth, PKCE). Kullanıcı developer.spotify.com'da kendi uygulamasını açar,
/// Client ID'yi Ayarlar'a yapıştırır ve bir kez giriş yapar. Şifre NotchPoint'e hiç gelmez;
/// sadece anahtarlar (token) Keychain'de saklanır.
@Observable
final class SpotifyAuth {
    static let shared = SpotifyAuth()

    /// developer.spotify.com'da uygulamanın "Redirect URIs" listesine birebir bu yazılmalı.
    /// Spotify geliştirici sayfası (Ayarlar › Müzik kurulum tarifinde kopyalanır).
    static let dashboardAddress = "developer.spotify.com/dashboard"
    static let redirectURI = "notchpoint://spotify-callback"
    static let callbackScheme = "notchpoint"

    /// Beğenme (kütüphane), oynatıcı durumu ve çalma listeleri için gereken izinler.
    private static let scopes = [
        "user-library-read", "user-library-modify",
        "user-read-playback-state", "user-modify-playback-state", "user-read-currently-playing",
        "playlist-read-private", "playlist-read-collaborative",
    ]

    private(set) var isConnected = false

    /// Çalma listesi izni verilmiş mi. Bu izin sonradan eklendi; eski bağlantıda yoksa
    /// bir kez yeniden bağlanmak gerekir.
    var canReadPlaylists: Bool { grantedScopes?.contains("playlist-read-private") == true }
    private(set) var grantedScopes: String?

    nonisolated struct Tokens: Codable, Sendable {
        var accessToken: String
        var refreshToken: String
        var expiresAt: Date
        /// Spotify'ın verdiği izinler (boşlukla ayrılmış). Eski kayıtlarda yok.
        var scope: String?
    }

    enum AuthError: LocalizedError {
        case missingClientID
        case denied(String)
        case tokenRequestFailed(String)

        var errorDescription: String? {
            switch self {
            case .missingClientID: loc("Önce Client ID'yi gir.")
            case .denied(let reason): loc("Spotify izin vermedi (\(reason)).")
            case .tokenRequestFailed(let message): loc("Spotify girişi tamamlanamadı: \(message)")
            }
        }
    }

    @ObservationIgnored private var tokens: Tokens?
    /// Aynı anda birden çok istek anahtarı yenilemeye kalkmasın.
    @ObservationIgnored private var refreshTask: Task<Tokens, Error>?

    private init() {
        tokens = Keychain.load()
        isConnected = tokens != nil
        grantedScopes = tokens?.scope
    }

    private var clientID: String {
        AppSettings.shared.spotifyClientID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Giriş

    /// Giriş sayfasının adresi ve o girişe ait doğrulayıcı (PKCE).
    func makeAuthorizationRequest() throws -> (url: URL, verifier: String) {
        guard !clientID.isEmpty else { throw AuthError.missingClientID }
        let verifier = Self.randomString(length: 64)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URLEncoded

        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "scope", value: Self.scopes.joined(separator: " ")),
        ]
        return (components.url!, verifier)
    }

    /// Tarayıcıdan dönen adresteki kodu anahtarlarla değiştirir.
    func completeAuthorization(callbackURL: URL, verifier: String) async throws {
        let items = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let error = items.first(where: { $0.name == "error" })?.value {
            throw AuthError.denied(error)
        }
        guard let code = items.first(where: { $0.name == "code" })?.value else {
            throw AuthError.denied(loc("kod gelmedi"))
        }
        let tokens = try await requestTokens([
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "client_id": clientID,
            "code_verifier": verifier,
        ], previousRefreshToken: nil)
        store(tokens)
    }

    func disconnect() {
        tokens = nil
        Keychain.delete()
        isConnected = false
        grantedScopes = nil
    }

    // MARK: - Anahtar

    /// Geçerli erişim anahtarı; süresi dolmak üzereyse önce yenilenir.
    func accessToken() async throws -> String {
        guard let tokens else { throw AuthError.denied(loc("bağlı değil")) }
        if tokens.expiresAt.timeIntervalSinceNow > 60 { return tokens.accessToken }
        return try await refresh().accessToken
    }

    /// Spotify 401 dönerse (anahtar beklenmedik şekilde geçersiz) zorla yenilenir.
    func refresh() async throws -> Tokens {
        if let refreshTask { return try await refreshTask.value }
        guard let refreshToken = tokens?.refreshToken else { throw AuthError.denied(loc("bağlı değil")) }
        let task = Task {
            try await requestTokens([
                "grant_type": "refresh_token",
                "refresh_token": refreshToken,
                "client_id": clientID,
            ], previousRefreshToken: refreshToken)
        }
        refreshTask = task
        defer { refreshTask = nil }
        do {
            let newTokens = try await task.value
            store(newTokens)
            return newTokens
        } catch AuthError.tokenRequestFailed(let message) where message.contains("invalid_grant") {
            // İzin Spotify hesabından geri alınmış: yeniden bağlanmak gerekir.
            disconnect()
            throw AuthError.tokenRequestFailed(message)
        }
    }

    private func store(_ newTokens: Tokens) {
        var newTokens = newTokens
        // Yenileme cevabında izin listesi gelmeyebilir; önceki geçerli kalır.
        if newTokens.scope == nil { newTokens.scope = tokens?.scope }
        tokens = newTokens
        Keychain.save(newTokens)
        isConnected = true
        grantedScopes = newTokens.scope
    }

    private func requestTokens(_ form: [String: String], previousRefreshToken: String?) async throws -> Tokens {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var components = URLComponents()
        components.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
            .data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = object["access_token"] as? String
        else {
            throw AuthError.tokenRequestFailed(String(data: data, encoding: .utf8) ?? "")
        }
        let expiresIn = object["expires_in"] as? Double ?? 3600
        // Yenilemede Spotify yeni bir yenileme anahtarı vermeyebilir; eskisi geçerli kalır.
        let refreshToken = object["refresh_token"] as? String ?? previousRefreshToken ?? ""
        return Tokens(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: .now.addingTimeInterval(expiresIn),
            scope: object["scope"] as? String
        )
    }

    private static func randomString(length: Int) -> String {
        let characters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<length).map { _ in characters.randomElement()! })
    }
}

private extension Data {
    var base64URLEncoded: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Spotify anahtarlarının Keychain kaydı (tek kayıt).
private enum Keychain {
    /// Uygulamanın kimliğine bağlı (gerçek kurulumda `com.furkn.NotchPoint.spotify`): başka kimlikle derlenen deneme
    /// kopyası gerçek kurulumun Spotify girişini görmez, Anahtar Zinciri de ona şifre sormaz.
    private static let service = (Bundle.main.bundleIdentifier ?? AppSupport.mainBundleID) + ".spotify"
    private static let account = "tokens"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func load() -> SpotifyAuth.Tokens? {
        var search = query
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return try? JSONDecoder().decode(SpotifyAuth.Tokens.self, from: data)
    }

    static func save(_ tokens: SpotifyAuth.Tokens) {
        guard let data = try? JSONEncoder().encode(tokens) else { return }
        let attributes = [kSecValueData as String: data]
        if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    static func delete() {
        SecItemDelete(query as CFDictionary)
    }
}
