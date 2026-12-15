import FractalAPI
import Foundation
import GRDB
import os

/// One user's copy of everything they own, as the feed sends it, plus their queue of unsent changes.
///
/// Records are kept as the server's JSON, so nothing is lost to a field this build doesn't know.
/// What a screen shows is never stored: it is the record with the effects of every queued change laid
/// over it (`entities`), so a refused change simply drops out, and the queue's own rows are the only
/// copy of anything not yet on the server.
public final class Mirror: Sendable {
    public let userId: String
    /// A pool on disk (reads run beside writes, so a sync never holds up a screen); a queue in memory, for tests.
    let database: any DatabaseWriter

    /// Opens (or creates) the mirror at `path`; nil keeps it in memory, for tests.
    public init(userId: String, path: String?) throws {
        self.userId = userId
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        if let path {
            database = try DatabasePool(path: path, configuration: configuration)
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
        // Indexed facts about each record, so a screen can ask for a few sessions, or their summaries, without
        // decoding every one (a session holds its activities, sets and metrics: ~32KB each); and a version per
        // type and root, so an observation re-reads only when its kind of record changes.
        migrator.registerMigration("v2") { db in
            for table in ["records", "staging"] {
                try db.alter(table: table) { t in
                    t.add(column: "sort_key", .text)
                    t.add(column: "open", .boolean).notNull().defaults(to: false)
                    t.add(column: "kind", .text)
                    t.add(column: "summary", .blob)
                }
            }
            try db.create(index: "records_by_sort", on: "records", columns: ["type", "root_id", "sort_key"])
            try db.create(index: "records_open", on: "records", columns: ["type", "root_id", "open"])
            try db.create(table: "record_versions") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("type", .text).notNull()
                t.column("root_id", .text).notNull()
                t.column("version", .integer).notNull().defaults(to: 0)
                t.uniqueKey(["type", "root_id"])
            }
            for (event, row) in [("insert", "NEW"), ("update", "NEW"), ("delete", "OLD")] {
                try db.execute(sql: """
                    CREATE TRIGGER records_version_\(event) AFTER \(event.uppercased()) ON records BEGIN
                        INSERT INTO record_versions (type, root_id, version) VALUES (\(row).type, IFNULL(\(row).root_id, ''), 1)
                        ON CONFLICT (type, root_id) DO UPDATE SET version = version + 1;
                    END
                    """)
            }
            // Records already kept: the same facts `derived` gives new ones, worked out by SQLite.
            try db.execute(sql: Self.derivedSQL)
        }
        // The session a note belongs to, so Session Detail reads its own notes, not every note.
        migrator.registerMigration("v3") { db in
            for table in ["records", "staging"] {
                try db.alter(table: table) { t in t.add(column: "session_id", .text) }
            }
            try db.create(index: "records_by_session", on: "records", columns: ["type", "root_id", "session_id"])
            try db.execute(sql: Self.sessionIdSQL)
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

    /// What a screen reads: entities of one type, and optionally only some of them, or their summaries.
    public struct Query: Sendable, Hashable {
        public var type: String
        public var rootId: String?
        /// Only these.
        public var ids: Set<String>?
        /// Sessions not completed and not deleted (`open`), or the rest.
        public var open: Bool?
        /// Sessions of this `session_type` ("quick").
        public var kind: String?
        /// Notes of this session.
        public var sessionId: String?
        /// Each as its summary (`summary(of:)`): a session without its activities and sections.
        public var summaries = false
        /// Latest first (session_start, else created_at), at most `limit`.
        public var newestFirst = false
        public var limit: Int?

        public init(_ type: String, rootId: String? = nil, ids: Set<String>? = nil, open: Bool? = nil, kind: String? = nil,
                    sessionId: String? = nil, summaries: Bool = false, newestFirst: Bool = false, limit: Int? = nil) {
            self.type = type
            self.rootId = rootId
            self.ids = ids
            self.open = open
            self.kind = kind
            self.sessionId = sessionId
            self.summaries = summaries
            self.newestFirst = newestFirst
            self.limit = limit
        }

        /// Whether an entity (with queued changes laid over) still answers the query.
        func admits(_ data: JSONValue) -> Bool {
            let facts = Mirror.derived(type: type, data: data)
            return (open == nil || facts.open == open) && (kind == nil || facts.kind == kind)
                && (sessionId == nil || facts.sessionId == sessionId)
        }
    }

    /// The same read, again whenever the records or the queue change.
    public func observe(_ type: String, rootId: String? = nil) -> AsyncValueObservation<[Entity]> {
        observe(Query(type, rootId: rootId))
    }

    /// `query`'s entities, read again only when records of its type (in its root) or the queue change.
    public func observe(_ query: Query) -> AsyncValueObservation<[Entity]> {
        let observation: ValueObservation<ValueReducers.Fetch<[Entity]>>
        if let version = try? versionRow(type: query.type, rootId: query.rootId) {
            observation = ValueObservation.tracking(region: Table("record_versions").filter(key: version), Table("ops"),
                                                    fetch: { db in try Self.entities(db, query) })
        } else {
            observation = ValueObservation.tracking { db in try Self.entities(db, query) }
        }
        return observation.removeDuplicates().values(in: database)
    }

    /// The row the triggers bump when `type`'s records in `rootId` change (any root's, without one: the whole table).
    private func versionRow(type: String, rootId: String?) throws -> Int64? {
        guard let rootId else { return nil }
        return try database.write { db in
            try db.execute(sql: "INSERT OR IGNORE INTO record_versions (type, root_id, version) VALUES (?, ?, 0)",
                           arguments: [type, rootId])
            return try Int64.fetchOne(db, sql: "SELECT id FROM record_versions WHERE type = ? AND root_id = ?",
                                      arguments: [type, rootId])
        }
    }

    static func entities(_ db: Database, type: String, rootId: String?, id: String?) throws -> [Entity] {
        try entities(db, Query(type, rootId: rootId, ids: id.map { [$0] }))
    }

    static func entities(_ db: Database, _ query: Query) throws -> [Entity] {
        let timing = Perf.begin("mirror.fetch", query.type)
        var count = 0
        defer { Perf.end(timing, "\(count)") }
        let column = query.summaries ? "COALESCE(summary, data)" : "data"
        var sql = "SELECT rowid, id, root_id, \(column) AS data FROM records WHERE type = ?"
        var arguments: StatementArguments = [query.type]
        if let rootId = query.rootId {
            sql += " AND root_id = ?"
            arguments += [rootId]
        }
        if let ids = query.ids {
            sql += " AND id IN (\(ids.map { _ in "?" }.joined(separator: ",")))"
            arguments += StatementArguments(Array(ids))
        }
        if let open = query.open {
            sql += " AND open = ?"
            arguments += [open]
        }
        if let kind = query.kind {
            sql += " AND kind = ?"
            arguments += [kind]
        }
        if let sessionId = query.sessionId {
            sql += " AND session_id = ?"
            arguments += [sessionId]
        }
        sql += query.newestFirst ? " ORDER BY sort_key DESC, rowid DESC" : " ORDER BY rowid"
        if let limit = query.limit { sql += " LIMIT \(limit)" }
        var byId: [String: (rootId: String?, data: JSONValue?, pending: Bool)] = [:]
        var order: [String] = []
        // Whole sessions (35KB each) aren't kept: they're read a few at a time.
        let keep = !(query.type == "session" && !query.summaries)
        for row in try Row.fetchAll(db, sql: sql, arguments: arguments) {
            let entityId: String = row["id"]
            let data: Data = row["data"]
            byId[entityId] = (row["root_id"], try decoded(data, rowid: row["rowid"], summary: query.summaries, keep: keep), false)
            order.append(entityId)
        }
        // Queued changes go over the whole record (a summary, or a record the query passed over, may be what they change).
        var touched: [String: (rootId: String?, data: JSONValue?, pending: Bool)] = [:]
        for op in try QueuedOp.overlaying(db) {
            for effect in op.effects where effect.type == query.type && (query.ids?.contains(effect.id) ?? true)
                && (query.rootId == nil || effect.rootId == query.rootId) {
                let current = try touched[effect.id] ?? Self.stored(db, type: query.type, id: effect.id)
                touched[effect.id] = (effect.rootId ?? current?.rootId, effect.apply(to: current?.data ?? nil),
                                      op.state == .pending || current?.pending == true)
            }
        }
        for (entityId, entry) in touched {
            if byId[entityId] == nil { order.append(entityId) }
            let admitted = entry.data.map(query.admits) ?? false
            byId[entityId] = (entry.rootId, admitted ? entry.data.map { query.summaries ? summary(of: query.type, $0) : $0 } : nil,
                              entry.pending)
        }
        var found = order.compactMap { entityId -> Entity? in
            guard let entry = byId[entityId], let data = entry.data else { return nil }
            return Entity(type: query.type, id: entityId, rootId: entry.rootId, data: data, pending: entry.pending)
        }
        if query.newestFirst && !touched.isEmpty {
            found.sort { (derived(type: query.type, data: $0.data).sortKey ?? "") > (derived(type: query.type, data: $1.data).sortKey ?? "") }
        }
        if let limit = query.limit, found.count > limit { found = Array(found.prefix(limit)) }
        count = found.count
        return found
    }

    /// Records decoded before, by the stored row and its length, each kept with the bytes it was decoded from:
    /// a re-read decodes only what changed since. A hit counts only when the bytes are the same, because the
    /// cache is shared by every mirror in the process (one per account, several in tests) and a row's number
    /// can come back with other data (a snapshot replaces every row; a replaced newest row keeps its number).
    private static let decodedRows = OSAllocatedUnfairLock<[RowKey: (data: Data, value: JSONValue)]>(initialState: [:])

    private struct RowKey: Hashable {
        let rowid: Int64
        let summary: Bool
        let length: Int
    }

    private static func decoded(_ data: Data, rowid: Int64, summary: Bool, keep: Bool) throws -> JSONValue {
        let key = RowKey(rowid: rowid, summary: summary, length: data.count)
        if keep, let known = decodedRows.withLock({ $0[key] }), known.data == data { return known.value }
        let value = try JSONDecoder().decode(JSONValue.self, from: data)
        if keep {
            decodedRows.withLock { cache in
                if cache.count > 40_000 { cache.removeAll(keepingCapacity: true) }
                cache[key] = (data, value)
            }
        }
        return value
    }

    /// A record as stored, before queued changes.
    private static func stored(_ db: Database, type: String, id: String) throws -> (rootId: String?, data: JSONValue?, pending: Bool)? {
        guard let row = try Row.fetchOne(db, sql: "SELECT root_id, data FROM records WHERE type = ? AND id = ?", arguments: [type, id])
        else { return nil }
        return (row["root_id"], try JSONDecoder().decode(JSONValue.self, from: row["data"] as Data), false)
    }

    // MARK: Indexed facts

    /// `derived` and `summary(of:)` for every session already kept, in SQL (the v2 migration).
    static let derivedSQL: String = {
        let text = "CAST(data AS TEXT)"
        let field = { (name: String) in "COALESCE(json_extract(\(text), '$.\(name)'), json_extract(\(text), '$.attributes.\(name)'))" }
        return """
            UPDATE records SET
                sort_key = COALESCE(\(field("session_start")), \(field("created_at"))),
                open = (COALESCE(\(field("completed")), 0) != 1 AND \(field("deleted_at")) IS NULL),
                kind = \(field("session_type")),
                summary = CAST(json_set(
                    json_remove(\(text), '$.attributes.session_data.sections', '$.session_data.sections', '$.template_data.sections'),
                    '$.activity_instances',
                    json((SELECT json_group_array(json_object(
                        'activity_definition_id', json_extract(value, '$.activity_definition_id'),
                        'associated_goal_ids', json(json_extract(value, '$.associated_goal_ids')),
                        'deleted_at', json_extract(value, '$.deleted_at')))
                          FROM json_each(\(text), '$.activity_instances')))) AS BLOB)
            WHERE type = 'session'
            """
    }()

    /// `derived`'s session_id for every note already kept, in SQL (the v3 migration).
    static let sessionIdSQL = """
        UPDATE records SET session_id = COALESCE(json_extract(CAST(data AS TEXT), '$.session_id'),
                                                 json_extract(CAST(data AS TEXT), '$.attributes.session_id'))
        WHERE type = 'note'
        """

    struct Derived: Equatable {
        var sortKey: String?
        var open: Bool
        var kind: String?
        var sessionId: String?
    }

    /// What the indexed columns hold for a record (the v2 migration works out the same in SQL).
    static func derived(type: String, data: JSONValue) -> Derived {
        let field = { (name: String) -> JSONValue? in
            for value in [data[name], data["attributes"]?[name]] { if let value, !value.isNull { return value } }
            return nil
        }
        if type == "note" { return Derived(sortKey: nil, open: false, kind: nil, sessionId: field("session_id")?.string) }
        guard type == "session" else { return Derived(sortKey: nil, open: false, kind: nil) }
        return Derived(sortKey: field("session_start")?.string ?? field("created_at")?.string,
                       open: field("completed")?.bool != true && field("deleted_at") == nil,
                       kind: field("session_type")?.string)
    }

    /// A session without what makes it heavy: its activities cut to what lists filter by (which activity, the
    /// goals it was linked to, whether deleted), and no plan sections. Other records as they are.
    public static func summary(of type: String, _ data: JSONValue) -> JSONValue {
        guard type == "session", var fields = data.object else { return data }
        fields["activity_instances"] = .array((data["activity_instances"]?.array ?? []).map { instance in
            ["activity_definition_id": instance["activity_definition_id"] ?? .null,
             "associated_goal_ids": instance["associated_goal_ids"] ?? .null,
             "deleted_at": instance["deleted_at"] ?? .null]
        })
        for key in ["attributes", "session_data", "template_data"] {
            guard var nested = fields[key]?.object else { continue }
            if key == "attributes", var sessionData = nested["session_data"]?.object {
                sessionData.removeValue(forKey: "sections")
                nested["session_data"] = .object(sessionData)
            } else {
                nested.removeValue(forKey: "sections")
            }
            fields[key] = .object(nested)
        }
        return .object(fields)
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
        let value = change.data ?? .null
        let data = try value.data()
        let facts = derived(type: change.type, data: value)
        let summary = change.type == "session" ? try summary(of: change.type, value).data() : nil
        try db.execute(
            sql: """
                INSERT OR REPLACE INTO \(table) (type, id, root_id, parent_id, data, sort_key, open, kind, summary, session_id)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [change.type, change.id, change.rootId, parentId(change), data, facts.sortKey, facts.open, facts.kind, summary, facts.sessionId])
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
