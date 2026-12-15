import FractalAPI
import Foundation
import GRDB
import Testing
@testable import FractalSync

private func session(_ id: String, start: String, completed: Bool = false, quick: Bool = false) -> Mirror.Change {
    let instances: JSONValue = .array((0..<3).map { ["id": .string("\(id)-i\($0)"), "sets": [["metrics": [["value": 1]]]]] })
    var data: JSONValue = ["id": .string(id), "name": .string("Session \(id)"), "session_start": .string(start),
                           "completed": .bool(completed), "activity_instances": instances,
                           "attributes": ["session_data": ["template_name": "Daily", "sections": [["items": instances]]]]]
    if quick { data = data.setting("session_type", "quick") }
    return .init(type: "session", id: id, rootId: "r", deleted: false, data: data)
}

private extension JSONValue {
    func setting(_ key: String, _ value: JSONValue) -> JSONValue {
        var fields = object ?? [:]
        fields[key] = value
        return .object(fields)
    }
}

@Suite("Asking the phone's copy for a few records")
struct MirrorQueryTests {
    let mirror = try! Mirror(userId: "u", path: nil)

    init() throws {
        try mirror.apply([session("a", start: "2026-11-01T09:00:00Z", completed: true),
                          session("b", start: "2026-11-03T09:00:00Z"),
                          session("c", start: "2026-11-02T09:00:00Z", completed: true, quick: true),
                          .init(type: "goal", id: "g", rootId: "r", deleted: false, data: ["id": "g", "name": "Goal"])],
                         cursor: "c0")
    }

    private func read(_ query: Mirror.Query) throws -> [Mirror.Entity] {
        try mirror.read { db in try Mirror.entities(db, query) }
    }

    @Test func openSessionsAreFoundWithoutReadingTheRest() throws {
        #expect(try read(.init("session", rootId: "r", open: true)).map(\.id) == ["b"])
        #expect(try read(.init("session", rootId: "r", kind: "quick")).map(\.id) == ["c"])
    }

    @Test func latestFirstWithALimit() throws {
        #expect(try read(.init("session", rootId: "r", newestFirst: true, limit: 2)).map(\.id) == ["b", "c"])
    }

    @Test func aSummaryIsTheSessionWithoutItsActivities() throws {
        let summary = try #require(try read(.init("session", rootId: "r", ids: ["b"], summaries: true)).first)
        #expect(summary.data["name"] == "Session b")
        // Its activities only as far as lists filter by them.
        #expect(summary.data["activity_instances"]?.array?.first == ["activity_definition_id": nil, "associated_goal_ids": nil,
                                                                      "deleted_at": nil])
        #expect(summary.data["attributes"]?["session_data"]?["template_name"] == "Daily")
        #expect(summary.data["attributes"]?["session_data"]?["sections"] == nil)
        // Records with no summary come whole.
        #expect(try read(.init("goal", rootId: "r", summaries: true)).first?.data["name"] == "Goal")
    }

    @Test func theMigrationWorksOutWhatSavingDoes() throws {
        let saved = try mirror.read { db in try Row.fetchAll(db, sql: "SELECT id, sort_key, open, kind, summary FROM records ORDER BY id") }
        try mirror.write { db in try db.execute(sql: Mirror.derivedSQL) }
        let migrated = try mirror.read { db in try Row.fetchAll(db, sql: "SELECT id, sort_key, open, kind, summary FROM records ORDER BY id") }
        #expect(saved.map { $0["sort_key"] as String? } == migrated.map { $0["sort_key"] as String? })
        #expect(saved.map { $0["open"] as Bool } == migrated.map { $0["open"] as Bool })
        #expect(saved.map { $0["kind"] as String? } == migrated.map { $0["kind"] as String? })
        let decode = { (row: Row) in (row["summary"] as Data?).flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) } }
        #expect(saved.map(decode) == migrated.map(decode))
    }

    @Test func aSessionsNotesAreFoundByTheSession() throws {
        try mirror.apply([.init(type: "note", id: "n1", rootId: "r", deleted: false, data: ["id": "n1", "session_id": "b"]),
                          .init(type: "note", id: "n2", rootId: "r", deleted: false, data: ["id": "n2", "attributes": ["session_id": "b"]]),
                          .init(type: "note", id: "n3", rootId: "r", deleted: false, data: ["id": "n3", "session_id": "a"])],
                         cursor: "c1")
        #expect(try read(.init("note", rootId: "r", sessionId: "b")).map(\.id) == ["n1", "n2"])
        let saved = try mirror.read { db in try Row.fetchAll(db, sql: "SELECT session_id FROM records WHERE type = 'note' ORDER BY id") }
        try mirror.write { db in try db.execute(sql: "UPDATE records SET session_id = NULL; " + Mirror.sessionIdSQL) }
        let migrated = try mirror.read { db in try Row.fetchAll(db, sql: "SELECT session_id FROM records WHERE type = 'note' ORDER BY id") }
        #expect(saved.map { $0["session_id"] as String? } == migrated.map { $0["session_id"] as String? })
    }

    @Test func aQueuedChangeCountsAgainstTheQuery() async throws {
        let server = FakeServer { _ in throw Offline() }
        let log = OpLog(mirror: mirror, api: client(server), clock: ServerClock())
        try await log.submit(OpDraft(scope: "b", kind: "record.session.update", method: "PUT", path: "r/sessions/b",
                                     body: ["completed": true],
                                     effects: [Effect(type: "session", id: "b", rootId: "r", edits: [.set([.key("completed")], true)])],
                                     entityIds: ["b"]))
        #expect(try read(.init("session", rootId: "r", open: true)).isEmpty)
        let summary = try #require(try read(.init("session", rootId: "r", ids: ["b"], summaries: true)).first)
        #expect(summary.data["completed"] == true && summary.data["activity_instances"]?.array?.first?["sets"] == nil && summary.pending)
    }

    @Test func anObservationReadsAgainOnlyForItsOwnType() async throws {
        let reads = AsyncCounter()
        let task = Task {
            for try await _ in mirror.observe(.init("goal", rootId: "r")) { await reads.add() }
        }
        try await Task.sleep(for: .milliseconds(150))
        #expect(await reads.value == 1)
        try mirror.apply([session("d", start: "2026-11-04T09:00:00Z")], cursor: "c1")
        try await Task.sleep(for: .milliseconds(150))
        #expect(await reads.value == 1, "a session changing doesn't read the goals again")
        try mirror.apply([.init(type: "goal", id: "g", rootId: "r", deleted: false, data: ["id": "g", "name": "Renamed"])], cursor: "c2")
        try await Task.sleep(for: .milliseconds(150))
        #expect(await reads.value == 2)
        task.cancel()
    }
}

private actor AsyncCounter {
    var value = 0
    func add() { value += 1 }

    /// Each mirror reads its own records, though the decoded-record cache is shared across the process.
    @Test func mirrorsWithTheSameRowsReadTheirOwnRecords() throws {
        func note(_ content: String) -> Mirror.Change {
            .init(type: "note", id: "n", rootId: "r", deleted: false, data: ["id": "n", "content": .string(content)])
        }
        let phone = try Mirror(userId: "phone", path: nil)
        let laptop = try Mirror(userId: "laptop", path: nil)
        // Same row, same length, different words.
        try phone.apply([note("Written on the phone")], cursor: "c1")
        try laptop.apply([note("Written on the Mac!!")], cursor: "c1")
        #expect(try phone.entities("note").first?.data["content"] == "Written on the phone")
        #expect(try laptop.entities("note").first?.data["content"] == "Written on the Mac!!")

        // A snapshot replaces every row, so row numbers come back holding other data.
        try phone.stage([note("Changed on the web..")], nextPage: nil)
        try phone.finishSnapshot(cursor: "c2")
        #expect(try phone.entities("note").first?.data["content"] == "Changed on the web..")
    }
}
