import FractalAPI
import Foundation
import GRDB

/// One user's copy of everything they own, as the feed sends it, plus their queue of unsent changes.
///
/// Records are kept as the server's JSON, so nothing is lost to a field this build doesn't know.
/// What a screen shows is never stored: it is the record with the effects of every queued change laid
/// over it (`entities`), so a refused change simply drops out, and the queue's own rows are the only
/// copy of anything not yet on the server.
public final class Mirror: Sendable {
    public let userId: String
    let database: DatabaseQueue

    /// Opens (or creates) the mirror at `path`; nil keeps it in memory, for tests.
    public init(userId: String, path: String?) throws {
        self.userId = userId
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        if let path {
            database = try DatabaseQueue(path: path, configuration: configuration)
        } else {
            database = try DatabaseQueue(configuration: configuration)
        }
        try Self.migrator.migrate(database)
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            for table in ["records", "staging"] {
                try db.create(table: table) { t in
                    t.column("type", .text).notNull()
                    t.column("id", .text).notNull()
                    t.column("root_id", .text)
                    t.column("parent_id", .text)
                    t.column("data", .blob).notNull()
                    t.primaryKey(["type", "id"])
                }
            }
            try db.create(index: "records_by_root", on: "records", columns: ["type", "root_id"])
            try db.create(table: "meta") { t in
                t.primaryKey("key", .text)
                t.column("value", .text)
            }
            try db.create(table: "ops") { t in
                t.primaryKey("op_id", .text)
                t.column("seq", .integer).notNull().unique()
                t.column("scope", .text)
                t.column("kind", .text).notNull()
                t.column("method", .text).notNull()
                t.column("path", .text).notNull()
                t.column("body", .blob)
                t.column("body_prepared", .boolean).notNull().defaults(to: false)
                t.column("idempotency_key", .text).notNull()
                t.column("entity_ids", .text).notNull()
                t.column("creates", .text).notNull()
                t.column("effects", .blob).notNull()
                t.column("coalesce_key", .text)
                t.column("state", .text).notNull()
                t.column("attempts", .integer).notNull().defaults(to: 0)
                t.column("server_failures", .integer).notNull().defaults(to: 0)
                t.column("first_server_failure_at", .double)
                t.column("next_attempt_at", .double).notNull().defaults(to: 0)
                t.column("last_error", .blob)
                t.column("created_at", .double).notNull()
                t.column("acked_generation", .integer)
                t.column("rejected_at", .double)
            }
        }
        return migrator
    }

    /// A synchronous transaction, so async callers don't get GRDB's async overload.
    func write<T>(_ block: (Database) throws -> T) throws -> T { try database.write(block) }
    func read<T>(_ block: (Database) throws -> T) throws -> T { try database.read(block) }

    // MARK: Records

    public struct Entity: Sendable, Hashable, Identifiable {
        public var type: String
        public var id: String
        public var rootId: String?
        public var data: JSONValue
        /// A queued change touches it that the server hasn't confirmed.
        public var pending: Bool
    }

    /// Every entity of `type` (in `rootId`, when given), with queued changes laid over.
    public func entities(_ type: String, rootId: String? = nil) throws -> [Entity] {
        try database.read { db in try Self.entities(db, type: type, rootId: rootId, id: nil) }
    }

    public func entity(_ type: String, id: String) throws -> Entity? {
        try database.read { db in try Self.entities(db, type: type, rootId: nil, id: id).first }
    }

    /// The same read, again whenever the records or the queue change.
    public func observe(_ type: String, rootId: String? = nil) -> AsyncValueObservation<[Entity]> {
        ValueObservation.tracking { db in try Self.entities(db, type: type, rootId: rootId, id: nil) }
            .removeDuplicates()
            .values(in: database)
    }

    static func entities(_ db: Database, type: String, rootId: String?, id: String?) throws -> [Entity] {
        let timing = Perf.begin("mirror.fetch", type)
        var count = 0
        defer { Perf.end(timing, "\(count)") }
        var sql = "SELECT id, root_id, data FROM records WHERE type = ?"
        var arguments: StatementArguments = [type]
        if let rootId {
            sql += " AND root_id = ?"
            arguments += [rootId]
        }
        if let id {
            sql += " AND id = ?"
            arguments += [id]
        }
        var byId: [String: (rootId: String?, data: JSONValue?, pending: Bool)] = [:]
        var order: [String] = []
        for row in try Row.fetchAll(db, sql: sql + " ORDER BY rowid", arguments: arguments) {
            let entityId: String = row["id"]
            byId[entityId] = (row["root_id"], try JSONDecoder().decode(JSONValue.self, from: row["data"] as Data), false)
            order.append(entityId)
        }
        for op in try QueuedOp.overlaying(db) {
            for effect in op.effects where effect.type == type && (id == nil || effect.id == id)
                && (rootId == nil || effect.rootId == rootId) {
                let current = byId[effect.id]
                if current == nil { order.append(effect.id) }
                byId[effect.id] = (effect.rootId ?? current?.rootId, effect.apply(to: current?.data ?? nil),
                                   op.state == .pending || current?.pending == true)
            }
        }
        let found = order.compactMap { entityId -> Entity? in
            guard let entry = byId[entityId], let data = entry.data else { return nil }
            return Entity(type: type, id: entityId, rootId: entry.rootId, data: data, pending: entry.pending)
        }
        count = found.count
        return found
    }

    // MARK: Feed

    /// One change from the feed, as the server sent it; `data` is nil when the entity is gone.
    public struct Change: Sendable, Decodable {
        package init(type: String, id: String, rootId: String?, deleted: Bool, data: JSONValue?) {
            self.type = type
            self.id = id
            self.rootId = rootId
            self.deleted = deleted
            self.data = data
        }

        public var type: String
        public var id: String
        public var rootId: String?
        public var deleted: Bool
        public var data: JSONValue?

        enum CodingKeys: String, CodingKey {
            case type, id, deleted, data
            case rootId = "root_id"
        }
    }

    /// Applies feed changes and moves the cursor, together: a crash between them can't skip a change.
    package func apply(_ changes: [Change], cursor: String) throws {
        try database.write { db in
            for change in changes {
                if change.deleted || change.data == nil {
                    try db.execute(sql: "DELETE FROM records WHERE type = ? AND id = ?", arguments: [change.type, change.id])
                } else {
                    try Self.put(db, table: "records", change)
                }
            }
            try Self.setMeta(db, "cursor", cursor)
        }
    }

    /// Keeps one snapshot page aside, with where the next page starts.
    func stage(_ changes: [Change], nextPage: String?) throws {
        try database.write { db in
            if try Self.meta(db, "snapshot_page") == nil {
                try db.execute(sql: "DELETE FROM staging")
            }
            for change in changes where !change.deleted && change.data != nil {
                try Self.put(db, table: "staging", change)
            }
            try Self.setMeta(db, "snapshot_page", nextPage ?? "")
        }
    }

    /// The finished snapshot replaces the records in one step; nothing shows half a download.
    func finishSnapshot(cursor: String) throws {
        try database.write { db in
            try db.execute(sql: "DELETE FROM records")
            try db.execute(sql: "INSERT INTO records SELECT * FROM staging")
            try db.execute(sql: "DELETE FROM staging")
            try Self.setMeta(db, "snapshot_page", nil)
            try Self.setMeta(db, "cursor", cursor)
        }
    }

    /// Forgets the position, so the next pull starts from a snapshot. The queue is kept.
    func resetCursor() throws {
        try database.write { db in
            try Self.setMeta(db, "cursor", nil)
            try Self.setMeta(db, "snapshot_page", nil)
        }
    }

    public var cursor: String? { get throws { try database.read { try Self.meta($0, "cursor") } } }

    /// A read the feed doesn't carry (the system's goal levels, say), kept for offline use.
    public func cached(_ key: String) throws -> JSONValue? {
        try database.read { db in
            try Self.meta(db, "cache:\(key)").map { try JSONDecoder().decode(JSONValue.self, from: Data($0.utf8)) }
        }
    }

    public func cache(_ key: String, _ value: JSONValue) throws {
        let text = String(decoding: try value.data(), as: UTF8.self)
        try database.write { db in try Self.setMeta(db, "cache:\(key)", text) }
    }
    var snapshotPage: String? { get throws { try database.read { try Self.meta($0, "snapshot_page") } } }

    /// Whether a first download has ever finished on this device.
    public var hasSynced: Bool { get throws { try cursor != nil } }

    private static func put(_ db: Database, table: String, _ change: Change) throws {
        let data = try (change.data ?? .null).data()
        try db.execute(
            sql: "INSERT OR REPLACE INTO \(table) (type, id, root_id, parent_id, data) VALUES (?, ?, ?, ?, ?)",
            arguments: [change.type, change.id, change.rootId, parentId(change), data])
    }

    /// Goals keep their parent under `attributes`; it is indexed for the tree.
    static func parentId(_ change: Change) -> String? {
        change.data?["attributes"]?["parent_id"]?.string ?? change.data?["parent_id"]?.string
    }

    static func meta(_ db: Database, _ key: String) throws -> String? {
        try String.fetchOne(db, sql: "SELECT value FROM meta WHERE key = ?", arguments: [key])
    }

    static func setMeta(_ db: Database, _ key: String, _ value: String?) throws {
        if let value {
            try db.execute(sql: "INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)", arguments: [key, value])
        } else {
            try db.execute(sql: "DELETE FROM meta WHERE key = ?", arguments: [key])
        }
    }
}
