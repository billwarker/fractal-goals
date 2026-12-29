import FractalAPI
import Foundation
import Synchronization
import Testing
@testable import FractalSync

private func goal(_ id: String, _ name: String, parent: String? = nil) -> JSONValue {
    ["id": .string(id), "name": .string(name), "attributes": ["parent_id": parent.map(JSONValue.string) ?? .null, "root_id": "r"]]
}

private func rename(_ id: String, to name: String, scope: String? = nil) -> OpDraft {
    OpDraft(scope: scope, kind: "record.goal.update", method: "PUT", path: "r/goals/\(id)", body: ["name": .string(name)],
            effects: [Effect(type: "goal", id: id, rootId: "r", edits: [.set([.key("name")], .string(name))])],
            entityIds: [id])
}

private func snapshotAnswer(_ goals: [JSONValue], cursor: String = "c1") -> FakeServer.Answer {
    { sent in
        switch sent.path {
        case "sync/snapshot":
            return (200, ["changes": .array(goals.map { ["type": "goal", "id": $0["id"]!, "root_id": "r", "deleted": false, "data": $0] }),
                          "next_page": nil, "cursor": .string(cursor)])
        case "sync/changes":
            return (200, ["changes": [], "cursor": .string(cursor), "has_more": false])
        default:
            return (200, [:])
        }
    }
}

@Suite("The queue of unsent changes")
struct OpLogTests {
    let mirror = try! Mirror(userId: "u", path: nil)

    @Test func aChangeIsShownOnceSavedAndSentWithItsKeyEveryTime() async throws {
        let attempts = Mutex(0)
        let server = FakeServer { _ in
            attempts.withLock { $0 += 1 }
            return attempts.withLock { $0 } == 1 ? (503, ["error": "Busy"]) : (200, [:])
        }
        let clock = TestClock()
        let log = OpLog(mirror: mirror, api: client(server), clock: ServerClock(), now: { clock.now }, random: { 0 })
        try mirror.apply([.init(type: "goal", id: "g", rootId: "r", deleted: false, data: goal("g", "Old"))], cursor: "c0")

        try await log.submit(rename("g", to: "New"))
        #expect(try mirror.entity("goal", id: "g")?.data["name"] == "New")
        #expect(try mirror.entity("goal", id: "g")?.pending == true)
        await log.drain()
        clock.advance(5)
        await log.drain()

        let keys = server.sent.map { $0.headers["Idempotency-Key"] }
        #expect(keys.count == 2 && keys[0] != nil && keys[0] == keys[1])
        // Saved, and still shown until a pull begun after it has finished.
        #expect(try await log.ops().map(\.state) == [.acked])
        #expect(try mirror.entity("goal", id: "g")?.data["name"] == "New")
    }

    @Test(arguments: [
        ["error": "Validation failed", "details": [["field": "sequence", "message": "Pick a sibling"]]],
        ["error": "Pick a sibling", "field": "sequence"],
    ] as [JSONValue])
    func aRefusalKeepsTheFieldAndItsMessage(answer: JSONValue) async throws {
        let server = FakeServer { _ in (400, answer) }
        let log = OpLog(mirror: mirror, api: client(server), clock: ServerClock(), now: { Date() }, random: { 0 })
        try await log.submit(rename("g", to: "New"))
        await log.drain()
        let error = try #require(try await log.ops().first?.lastError)
        #expect(error.field == "sequence")
        #expect(error.message == "Pick a sibling")
    }

    @Test func noSignalHoldsEverythingAndKeepsTheChange() async throws {
        let server = FakeServer { _ in throw Offline() }
        let clock = TestClock()
        let log = OpLog(mirror: mirror, api: client(server), clock: ServerClock(), now: { clock.now }, random: { 0 })
        try await log.submit(rename("g", to: "A", scope: "one"))
        try await log.submit(rename("h", to: "B", scope: "two"))
        await log.drain()
        // The connection failed, not the change: the other scope waits too.
        #expect(server.sent.count == 1)
        #expect(try await log.ops().allSatisfy { $0.state == .pending })
    }

    @Test func aRefusalGoesToReviewWithWhatDependsOnIt() async throws {
        let server = FakeServer { sent in
            sent.path == "r/goals" ? (400, ["error": "Name required"]) : (200, [:])
        }
        let log = OpLog(mirror: mirror, api: client(server), clock: ServerClock())
        try await log.submit(OpDraft(scope: nil, kind: "record.goal.create", method: "POST", path: "r/goals",
                                     body: ["id": "new", "name": ""],
                                     effects: [Effect(type: "goal", id: "new", rootId: "r", edits: [.replace(goal("new", ""))])],
                                     creates: ["new"]))
        try await log.submit(rename("new", to: "Named"))
        try await log.submit(rename("other", to: "Fine"))
        await log.drain()

        let states = try await log.ops().map { ($0.kind, $0.state, $0.lastError?.code) }
        #expect(states.map(\.1) == [.rejected, .rejected, .acked])
        #expect(states[1].2 == "dependency_rejected")
        // A refused create no longer shows.
        #expect(try mirror.entity("goal", id: "new") == nil)
        #expect(server.sent.map(\.path) == ["r/goals", "r/goals/other"])
    }

    @Test func aNewerValueReplacesAnUnsentOneAndDeletingWhatWasNeverSentSendsNothing() async throws {
        let server = FakeServer()
        let log = OpLog(mirror: mirror, api: client(server), clock: ServerClock(), isOnline: { false })
        var first = rename("g", to: "A")
        first.coalesceKey = "goal:g:name"
        var second = rename("g", to: "B")
        second.coalesceKey = "goal:g:name"
        try await log.submit(first)
        try await log.submit(second)
        #expect(try await log.ops().map { $0.body?["name"] } == ["B"])

        try await log.submit(OpDraft(scope: nil, kind: "record.note.create", method: "POST", path: "r/notes",
                                     body: ["id": "n"], creates: ["n"]))
        try await log.submit(OpDraft(scope: nil, kind: "record.note.delete", method: "DELETE", path: "r/notes/n",
                                     entityIds: ["n"], supersedes: ["n"]))
        #expect(try await log.ops().map(\.kind) == ["record.goal.update"])
    }

    @Test func aCreateTheServerAlreadyHoldsCountsAsSaved() async throws {
        let server = FakeServer { _ in (409, ["error": "Taken", "code": "client_id_taken", "already_created": true]) }
        let log = OpLog(mirror: mirror, api: client(server), clock: ServerClock())
        try await log.submit(OpDraft(scope: nil, kind: "record.note.create", method: "POST", path: "r/notes",
                                     body: ["id": "n"], creates: ["n"]))
        await log.drain()
        #expect(try await log.ops().map(\.state) == [.acked])
    }

    @Test func signedOutPausesUntilSignInIsRenewed() async throws {
        let server = FakeServer { _ in (401, ["error": "Expired"]) }
        let log = OpLog(mirror: mirror, api: client(server), clock: ServerClock())
        try await log.submit(rename("g", to: "A"))
        await log.drain()
        #expect(await log.pausedForAuth)
        server.answer { _ in (200, [:]) }
        await log.resumeAfterAuth()
        await log.drain()
        #expect(try await log.ops().map(\.state) == [.acked])
    }

    @Test func aChangeThatNeedsAnotherScopesCreateWaitsForIt() throws {
        let ops = [
            QueuedOp.test(seq: 1, scope: "session-1", path: "r/sessions/s1/activities", body: ["activity_id": "new-activity"]),
            QueuedOp.test(seq: 2, scope: nil, path: "r/activities", body: ["id": "new-activity"], creates: ["new-activity"]),
        ]
        #expect(QueueOrder.nextReady(ops, now: Date()).head?.seq == 2)
    }

    @Test func refusedChangesExpireAfterAWeek() async throws {
        let clock = TestClock()
        let server = FakeServer { _ in (400, ["error": "No"]) }
        let log = OpLog(mirror: mirror, api: client(server), clock: ServerClock(), now: { clock.now })
        try await log.submit(rename("g", to: "A"))
        await log.drain()
        clock.advance(6 * 86_400)
        try await log.expireRejected()
        #expect(try await log.ops().count == 1)
        clock.advance(86_400)
        try await log.expireRejected()
        #expect(try await log.ops().isEmpty)
    }
}

@Suite("Pulling the feed")
struct PullerTests {
    let mirror = try! Mirror(userId: "u", path: nil)

    @Test func aFirstDownloadIsShownOnlyWhenComplete() async throws {
        let pages = Mutex(0)
        let server = FakeServer { sent in
            #expect(sent.path == "sync/snapshot")
            let page = pages.withLock { count in
                count += 1
                return count
            }
            if page == 1 {
                #expect(sent.query["page"] == nil)
                return (200, ["changes": [["type": "goal", "id": "a", "root_id": "r", "deleted": false, "data": goal("a", "A")]],
                              "next_page": "p2", "cursor": nil])
            }
            #expect(sent.query["page"] == "p2")
            return (200, ["changes": [["type": "goal", "id": "b", "root_id": "r", "deleted": false, "data": goal("b", "B", parent: "a")]],
                          "next_page": nil, "cursor": "c1"])
        }
        let progress = Mutex<[Int?]>([])
        let puller = Puller(mirror: mirror, api: client(server), clock: ServerClock(),
                            onProgress: { update in progress.withLock { $0.append(update.downloaded) } })
        try await puller.pull()
        #expect(try mirror.entities("goal", rootId: "r").map(\.id) == ["a", "b"])
        #expect(try mirror.cursor == "c1")
        #expect(progress.withLock { $0 } == [0, 1, 2, nil])
    }

    @Test func changesApplyAndDeletionsRemove() async throws {
        try mirror.apply([.init(type: "goal", id: "a", rootId: "r", deleted: false, data: goal("a", "A")),
                          .init(type: "goal", id: "b", rootId: "r", deleted: false, data: goal("b", "B"))], cursor: "c1")
        let server = FakeServer { sent in
            #expect(sent.query["cursor"] == "c1")
            return (200, ["changes": [["type": "goal", "id": "a", "root_id": "r", "deleted": false, "data": goal("a", "A2")],
                                      ["type": "goal", "id": "b", "root_id": "r", "deleted": true, "data": nil]],
                          "cursor": "c2", "has_more": false])
        }
        try await Puller(mirror: mirror, api: client(server), clock: ServerClock()).pull()
        #expect(try mirror.entities("goal").map { $0.data["name"] } == ["A2"])
        #expect(try mirror.cursor == "c2")
    }

    /// Deleting a goal while the app is refreshing: the refresh under way has already read past it.
    @Test func aPullAskedForDuringAnotherSeesWhatChangedSince() async throws {
        try mirror.apply([.init(type: "goal", id: "a", rootId: "r", deleted: false, data: goal("a", "A"))], cursor: "c1")
        let reading = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let server = FakeServer { sent in
            guard sent.query["cursor"] == "c1" else {
                return (200, ["changes": [["type": "goal", "id": "a", "root_id": "r", "deleted": true, "data": nil]],
                              "cursor": "c3", "has_more": false])
            }
            reading.signal()
            _ = release.wait(timeout: .now() + 5)
            return (200, ["changes": [], "cursor": "c2", "has_more": false])
        }
        let puller = Puller(mirror: mirror, api: client(server), clock: ServerClock())
        let first = Task { try await puller.pull() }
        await withCheckedContinuation { done in DispatchQueue.global().async { reading.wait(); done.resume() } }
        let after = [Task { try await puller.pull() }, Task { try await puller.pull() }]
        try await Task.sleep(for: .milliseconds(100))
        release.signal()
        for pull in after { try await pull.value }
        #expect(try mirror.entity("goal", id: "a") == nil)
        try await first.value
    }

    @Test func aCursorTooOldStartsAgainFromASnapshotAndKeepsTheQueue() async throws {
        try mirror.apply([.init(type: "goal", id: "stale", rootId: "r", deleted: false, data: goal("stale", "Stale"))],
                         cursor: "expired")
        let server = FakeServer { sent in
            if sent.path == "sync/changes" { return (410, ["error": "Start from a snapshot", "code": "sync_reset_required"]) }
            return try snapshotAnswer([goal("fresh", "Fresh")])(sent)
        }
        let log = OpLog(mirror: mirror, api: client(server), clock: ServerClock(), isOnline: { false })
        try await log.submit(rename("fresh", to: "Mine"))
        try await Puller(mirror: mirror, api: client(server), clock: ServerClock()).pull()
        #expect(try mirror.entities("goal").map { $0.data["name"] } == ["Mine"])
        #expect(try await log.ops().count == 1)
    }

    @Test func aSavedChangeStopsBeingLaidOverOnceAPullBegunAfterItEnds() async throws {
        let server = FakeServer(snapshotAnswer([goal("g", "Old")]))
        let puller = Puller(mirror: mirror, api: client(server), clock: ServerClock())
        try await puller.pull()
        let log = OpLog(mirror: mirror, api: client(server), clock: ServerClock())
        try await log.submit(rename("g", to: "New"))
        await log.drain()
        #expect(try await log.ops().map(\.state) == [.acked])
        server.answer { sent in
            sent.path == "sync/changes"
                ? (200, ["changes": [["type": "goal", "id": "g", "root_id": "r", "deleted": false, "data": goal("g", "New")]],
                         "cursor": "c2", "has_more": false])
                : (200, [:])
        }
        try await puller.pull()
        #expect(try await log.ops().isEmpty)
        #expect(try mirror.entity("goal", id: "g")?.data["name"] == "New")
        #expect(try mirror.entity("goal", id: "g")?.pending == false)
    }
}

extension QueuedOp {
    static func test(seq: Int64, scope: String?, path: String, body: JSONValue?, creates: [String] = []) -> QueuedOp {
        QueuedOp(opId: "op-\(seq)", seq: seq, scope: scope, kind: "test", method: "POST", path: path, body: body,
                 bodyPrepared: false, idempotencyKey: "k-\(seq)", entityIds: creates, creates: creates, effects: [],
                 coalesceKey: nil, state: .pending, attempts: 0, serverFailures: 0, firstServerFailureAt: nil,
                 nextAttemptAt: .distantPast, lastError: nil, createdAt: Date(), ackedGeneration: nil, rejectedAt: nil)
    }
}
