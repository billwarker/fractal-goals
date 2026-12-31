import FractalAPI
import Foundation
import GRDB

/// A change waiting for the server: the request to replay, and what it does to the records meanwhile.
/// The same op kinds, requests and bodies as client/src/offline/, so the server sees one client.
public struct QueuedOp: Sendable, Hashable {
    public enum State: String, Sendable, Codable {
        /// Not yet saved by the server.
        case pending
        /// Saved; laid over the mirror until a pull begun after it has finished.
        case acked
        /// Refused. Kept, out of the overlay, until the user reviews it.
        case rejected
    }

    public var opId: String
    public var seq: Int64
    public var scope: String?
    public var kind: String
    public var method: String
    public var path: String
    public var body: JSONValue?
    public var bodyPrepared: Bool
    public var idempotencyKey: String
    public var entityIds: [String]
    public var creates: [String]
    public var effects: [Effect]
    public var coalesceKey: String?
    public var state: State
    public var attempts: Int
    public var serverFailures: Int
    public var firstServerFailureAt: Date?
    public var nextAttemptAt: Date
    public var lastError: StoredError?
    public var createdAt: Date
    public var ackedGeneration: Int64?
    public var rejectedAt: Date?

    /// Why the last send failed, kept for the review sheet and support.
    public struct StoredError: Sendable, Hashable, Codable {
        public var status: Int?
        public var code: String?
        public var message: String
        /// The session in progress elsewhere, when this one waits for it.
        public var activeSession: JSONValue?
        /// The field the server refused, for a form still open to show it beside.
        public var field: String?
    }
}

extension QueuedOp: FetchableRecord, PersistableRecord {
    public static let databaseTableName = "ops"

    public init(row: Row) throws {
        let decoder = JSONDecoder()
        opId = row["op_id"]
        seq = row["seq"]
        scope = row["scope"]
        kind = row["kind"]
        method = row["method"]
        path = row["path"]
        body = try (row["body"] as Data?).map { try decoder.decode(JSONValue.self, from: $0) }
        bodyPrepared = row["body_prepared"]
        idempotencyKey = row["idempotency_key"]
        entityIds = try decoder.decode([String].self, from: Data((row["entity_ids"] as String).utf8))
        creates = try decoder.decode([String].self, from: Data((row["creates"] as String).utf8))
        effects = try decoder.decode([Effect].self, from: row["effects"] as Data)
        coalesceKey = row["coalesce_key"]
        state = State(rawValue: row["state"]) ?? .rejected
        attempts = row["attempts"]
        serverFailures = row["server_failures"]
        firstServerFailureAt = (row["first_server_failure_at"] as Double?).map(Date.init(timeIntervalSince1970:))
        nextAttemptAt = Date(timeIntervalSince1970: row["next_attempt_at"])
        lastError = try (row["last_error"] as Data?).map { try decoder.decode(StoredError.self, from: $0) }
        createdAt = Date(timeIntervalSince1970: row["created_at"])
        ackedGeneration = row["acked_generation"]
        rejectedAt = (row["rejected_at"] as Double?).map(Date.init(timeIntervalSince1970:))
    }

    public func encode(to container: inout PersistenceContainer) throws {
        let encoder = JSONEncoder()
        container["op_id"] = opId
        container["seq"] = seq
        container["scope"] = scope
        container["kind"] = kind
        container["method"] = method
        container["path"] = path
        container["body"] = try body?.data()
        container["body_prepared"] = bodyPrepared
        container["idempotency_key"] = idempotencyKey
        container["entity_ids"] = String(decoding: try encoder.encode(entityIds), as: UTF8.self)
        container["creates"] = String(decoding: try encoder.encode(creates), as: UTF8.self)
        container["effects"] = try encoder.encode(effects)
        container["coalesce_key"] = coalesceKey
        container["state"] = state.rawValue
        container["attempts"] = attempts
        container["server_failures"] = serverFailures
        container["first_server_failure_at"] = firstServerFailureAt?.timeIntervalSince1970
        container["next_attempt_at"] = nextAttemptAt.timeIntervalSince1970
        container["last_error"] = try lastError.map { try encoder.encode($0) }
        container["created_at"] = createdAt.timeIntervalSince1970
        container["acked_generation"] = ackedGeneration
        container["rejected_at"] = rejectedAt?.timeIntervalSince1970
    }

    /// Ops whose effects show: the unsent and the saved-but-not-yet-pulled, in the order they were made.
    static func overlaying(_ db: Database) throws -> [QueuedOp] {
        try QueuedOp.fetchAll(db, sql: "SELECT * FROM ops WHERE state IN ('pending', 'acked') ORDER BY seq")
    }

    static func all(_ db: Database) throws -> [QueuedOp] {
        try QueuedOp.fetchAll(db, sql: "SELECT * FROM ops ORDER BY seq")
    }
}

/// Which change to send next, as client/src/offline/outboxQueue.js picks it.
enum QueueOrder {
    /// The oldest pending op of each scope, oldest first: order holds within a session, and one
    /// session's failing change never holds up another's.
    static func heads(_ ops: [QueuedOp]) -> [QueuedOp] {
        var seen = Set<String>()
        return ops.filter { $0.state == .pending }.sorted { $0.seq < $1.seq }.filter { seen.insert($0.scope ?? "").inserted }
    }

    /// The first head due to send, and when the next backing-off one is due.
    static func nextReady(_ ops: [QueuedOp], now: Date) -> (head: QueuedOp?, wakeAt: Date?) {
        let heads = heads(ops)
        let due = { (op: QueuedOp) in op.nextAttemptAt <= now }
        let waits = heads.filter { !due($0) }.map(\.nextAttemptAt)
        let waiting = waitsForAnotherScope(ops.filter { $0.state == .pending })
        let free = heads.filter { !waiting($0) }
        // Two scopes waiting for each other would wait forever: then the order they were made in decides.
        let head = free.isEmpty ? heads.first(where: due) : free.first(where: due)
        return (head, waits.min())
    }

    /// A change that mentions something another scope has still to create waits for it.
    static func waitsForAnotherScope(_ pending: [QueuedOp]) -> (QueuedOp) -> Bool {
        var createdIn: [String: String] = [:]
        for op in pending { for id in op.creates { createdIn[id] = op.scope ?? "" } }
        if createdIn.isEmpty { return { _ in false } }
        return { op in
            let body = (try? op.body?.data()).map { String(decoding: $0, as: UTF8.self) } ?? "null"
            let text = "\(op.path) \(body)"
            return createdIn.contains { id, scope in scope != (op.scope ?? "") && text.contains(id) }
        }
    }
}
