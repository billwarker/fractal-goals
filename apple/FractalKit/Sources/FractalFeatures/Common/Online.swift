import FractalAPI
import FractalSync
import Foundation
import Observation

/// A read the sync feed doesn't carry (a goal's timeline, a program's read models, a session's goal
/// view…): the answer this phone kept shows at once, then the server's replaces it when online. Kept in
/// the mirror's cache, so it reads the same offline.
@MainActor
@Observable
public final class CachedRead {
    public private(set) var value: JSONValue?
    /// What shows is the kept answer, and the server couldn't be reached for a newer one.
    public private(set) var stale = false
    public private(set) var loading = false
    /// The server's message when it refused (not when offline: then the kept answer stands).
    public private(set) var failure: String?
    /// A load has finished, whatever it found: what's here is all there will be until the next.
    public private(set) var settled = false
    let app: AppModel
    let path: String
    let query: [String: String]

    public init(app: AppModel, path: String, query: [String: String] = [:]) {
        self.app = app
        self.path = path
        self.query = query
    }

    var key: String {
        "read:" + path + (query.isEmpty ? "" : "?" + query.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "&"))
    }

    /// Shows the kept answer, then asks the server.
    public func load() async {
        let mirror = app.account?.mirror
        if value == nil, let kept = try? mirror?.cached(key) { value = kept }
        defer { settled = true }
        guard let api = app.account?.api else { stale = value != nil; return }
        loading = true
        defer { loading = false }
        do {
            let answer = try await api.get(path, query: query, as: JSONValue.self)
            value = answer
            stale = false
            failure = nil
            try? mirror?.cache(key, answer)
        } catch let error as APIError where error.status == nil {
            stale = value != nil
        } catch let error as APIError {
            failure = error.message
        } catch {
            failure = error.localizedDescription
        }
    }

    public var staleNotice: String? { stale ? "Showing what this phone kept. Connect to refresh." : nil }
}

/// A change the web makes straight to the server rather than through its outbox (completing or pausing a
/// goal, moving it, program changes…): sent now, then the feed pulled so the phone's copy follows.
public enum OnlineAction {
    public struct Failure: Error, Equatable, Sendable {
        public let message: String
        public let offline: Bool
        /// The server's name for the problem, when it gives one ("storage_reconnect").
        public var code: String?
    }

    /// Sends `method path` with a JSON body; the server's JSON answer, if any.
    @MainActor
    @discardableResult
    public static func send(_ app: AppModel, _ method: String, _ path: String, body: JSONValue? = nil,
                            query: [String: String] = [:]) async throws -> JSONValue? {
        guard let api = app.account?.api else { throw Failure(message: offlineMessage, offline: true) }
        do {
            let data = try body.map { try JSONEncoder().encode($0) }
            let response = try await api.request(method, path, body: data,
                                                 headers: data == nil ? [:] : ["Content-Type": "application/json"], query: query)
            await app.syncNow()
            return try? JSONDecoder().decode(JSONValue.self, from: response.data)
        } catch let error as APIError {
            throw Failure(message: error.status == nil ? offlineMessage : error.message, offline: error.status == nil, code: error.code)
        }
    }

    public static let offlineMessage = "You're offline. This change needs a connection."

    /// A failure's words for an alert.
    public static func message(_ error: any Error) -> String {
        (error as? Failure)?.message ?? (error as? APIError)?.message ?? error.localizedDescription
    }
}
