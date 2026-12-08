import FractalAPI
import Foundation
import Synchronization

/// A file: UI tests keep one signed-in session across the app's launches, so each run signs in once.
public struct FileCredentialStore: CredentialStore {
    let url: URL

    public init(url: URL) { self.url = url }

    public func load() throws -> Credentials? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try JSONDecoder().decode(Credentials.self, from: data)
    }

    public func save(_ credentials: Credentials) throws {
        try JSONEncoder().encode(credentials).write(to: url, options: .atomic)
    }

    public func clear() throws {
        try? FileManager.default.removeItem(at: url)
    }
}

#if canImport(Security)
import Security
#endif

/// What survives a restart: the device's refresh token and whose it is.
public struct Credentials: Sendable, Codable, Equatable {
    public var refreshToken: String
    public var userId: String
    public var deviceId: String?
}

/// Where the credentials are kept: the Keychain in the app, memory in tests.
public protocol CredentialStore: Sendable {
    func load() throws -> Credentials?
    func save(_ credentials: Credentials) throws
    func clear() throws
}

public final class MemoryCredentialStore: CredentialStore {
    private let stored = Mutex<Credentials?>(nil)
    public init(_ credentials: Credentials? = nil) { stored.withLock { $0 = credentials } }
    public func load() throws -> Credentials? { stored.withLock { $0 } }
    public func save(_ credentials: Credentials) throws { stored.withLock { $0 = credentials } }
    public func clear() throws { stored.withLock { $0 = nil } }
}

#if canImport(Security)
/// The Keychain, readable after the first unlock so a background refresh can sync; never leaves this device.
public struct KeychainCredentialStore: CredentialStore {
    let service: String

    public init(service: String = "com.fractalgoals.ios.session") { self.service = service }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: "device"]
    }

    public func load() throws -> Credentials? {
        var result: AnyObject?
        var lookup = query
        lookup[kSecReturnData as String] = true
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return try JSONDecoder().decode(Credentials.self, from: data)
    }

    public func save(_ credentials: Credentials) throws {
        let data = try JSONEncoder().encode(credentials)
        let update = [kSecValueData as String: data,
                      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as [String: Any]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(update) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    public struct KeychainError: LocalizedError {
        public var status: OSStatus

        /// What the Keychain said, with its code: -34018 (no keychain entitlement) is an unsigned build.
        public var errorDescription: String? {
            let reason = SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error"
            return "Couldn't keep you signed in on this device: \(reason) (\(status))."
        }
    }
}
#endif

/// This device's sign-in: a short access token in memory, renewed by a rotating refresh token
/// (services/device_auth_service.py). One renewal at a time: two with the same token would look like a
/// stolen one, and the server would sign the device out.
public actor AuthSession: AccessTokenProvider {
    public enum State: Sendable, Equatable {
        case signedOut
        case signedIn(userId: String)
    }

    private let api: APIClient
    private let store: any CredentialStore
    private let now: @Sendable () -> Date
    private var accessToken: (token: String, expiresAt: Date)?
    private var renewing: Task<String, any Error>?
    private var stateContinuations: [UUID: AsyncStream<State>.Continuation] = [:]
    public private(set) var state: State
    /// The signed-in user as the server last described them.
    public private(set) var user: JSONValue?

    public init(api: APIClient, store: any CredentialStore, now: @escaping @Sendable () -> Date = Date.init) {
        self.api = api
        self.store = store
        self.now = now
        state = (try? store.load()).flatMap { $0 }.map { .signedIn(userId: $0.userId) } ?? .signedOut
    }

    /// Every change of state, starting with the current one.
    public func states() -> AsyncStream<State> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<State>.makeStream()
        continuation.yield(state)
        stateContinuations[id] = continuation
        continuation.onTermination = { [weak self] _ in Task { await self?.forget(id) } }
        return stream
    }

    private func forget(_ id: UUID) { stateContinuations[id] = nil }

    private func set(_ next: State) {
        guard next != state else { return }
        state = next
        stateContinuations.values.forEach { $0.yield(next) }
    }

    public func signIn(identifier: String, password: String) async throws {
        let body: JSONValue = ["username_or_email": .string(identifier), "password": .string(password),
                               "platform": .string(api.configuration.platform),
                               "device_name": .string(api.configuration.deviceName)]
        let response = try await api.request("POST", "auth/token", body: try body.data())
        try keep(try JSONDecoder().decode(DeviceSession.self, from: response.data))
    }

    public func accessToken() async throws -> String? {
        if let accessToken, accessToken.expiresAt > now().addingTimeInterval(30) { return accessToken.token }
        guard case .signedIn = state else { return nil }
        return try await renewOnce()
    }

    public func renew(after token: String) async throws -> String? {
        // Someone else's renewal already replaced it.
        if let accessToken, accessToken.token != token { return accessToken.token }
        accessToken = nil
        guard case .signedIn = state else { return nil }
        return try await renewOnce()
    }

    private func renewOnce() async throws -> String {
        if let renewing { return try await renewing.value }
        let task = Task { try await self.refresh() }
        renewing = task
        defer { renewing = nil }
        return try await task.value
    }

    private func refresh() async throws -> String {
        guard let credentials = try store.load() else {
            end()
            throw APIError(status: 401, message: "Not signed in", method: "POST", path: "auth/token/refresh")
        }
        do {
            let body: JSONValue = ["refresh_token": .string(credentials.refreshToken)]
            let response = try await api.request("POST", "auth/token/refresh", body: try body.data())
            return try keep(try JSONDecoder().decode(DeviceSession.self, from: response.data))
        } catch let error as APIError where error.status == 401 || error.status == 403 {
            // Revoked, signed out everywhere, suspended or idle too long: this device's session is over.
            end()
            throw error
        }
    }

    /// Saved before the new token is used: until then the server still takes the old one.
    @discardableResult
    private func keep(_ session: DeviceSession) throws -> String {
        let userId = session.user["id"]?.string ?? ""
        try store.save(Credentials(refreshToken: session.refreshToken, userId: userId, deviceId: session.device?["id"]?.string))
        accessToken = (session.accessToken, now().addingTimeInterval(TimeInterval(session.expiresIn)))
        user = session.user
        set(.signedIn(userId: userId))
        return session.accessToken
    }

    /// Signs out here even with no signal; the server forgets an unused device on its own.
    public func signOut() async {
        let credentials = (try? store.load()) ?? nil
        end()
        if let token = credentials?.refreshToken {
            let body: JSONValue = ["refresh_token": .string(token)]
            _ = try? await api.request("POST", "auth/token/revoke", body: try body.data())
        }
    }

    private func end() {
        try? store.clear()
        accessToken = nil
        user = nil
        set(.signedOut)
    }

    struct DeviceSession: Decodable {
        var accessToken: String
        var expiresIn: Int
        var refreshToken: String
        var device: JSONValue?
        var user: JSONValue

        enum CodingKeys: String, CodingKey {
            case device, user
            case accessToken = "access_token"
            case expiresIn = "expires_in"
            case refreshToken = "refresh_token"
        }
    }
}
