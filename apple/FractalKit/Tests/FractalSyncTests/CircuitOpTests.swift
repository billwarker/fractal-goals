import FractalAPI
import Foundation
import Testing
@testable import FractalSync

/// The circuit cases in tests/fixtures/session_op_cases.json, worked out by client/src/offline/circuitOps.js.
@Suite("Circuit ops, as the web's circuitOps.js patches runs")
struct CircuitOpTests {
    static var fixture: JSONValue { SessionOpTests.fixture["circuit"]! }
    static var at: String { SessionOpTests.at }

    static func session(_ run: JSONValue, paused: Bool = false) -> JSONValue {
        ["id": "session-1", "root_id": "root-1", "is_paused": .bool(paused), "activity_instances": [],
         "attributes": ["session_data": ["sections": [["items": [["type": "circuit", "circuit_run_id": run["id"]!, "circuit": run]]]]]]]
    }

    static func patched(_ draft: OpDraft?, _ session: JSONValue) throws -> JSONValue? {
        let draft = try #require(draft)
        let next = draft.effects.reduce(session) { $1.apply(to: $0) ?? $0 }
        return CircuitOps.run(next, "run-1")
    }

    @Test func timers() throws {
        let run = Self.fixture["run"]!
        #expect(try Self.patched(CircuitOps.timer(rootId: "root-1", session: Self.session(run), runId: "run-1", action: .start, at: Self.at),
                                 Self.session(run)) == Self.fixture["start"])
        var started = run.object!
        started.merge(["status": "active", "time_start": "2026-11-27T10:10:00.000Z", "total_paused_seconds": 30]) { $1 }
        let session = Self.session(.object(started))
        #expect(try Self.patched(CircuitOps.timer(rootId: "root-1", session: session, runId: "run-1", action: .complete, at: Self.at), session)
                == Self.fixture["complete"])
        #expect(try Self.patched(CircuitOps.timer(rootId: "root-1", session: session, runId: "run-1", action: .reset, at: Self.at), session)
                == Self.fixture["reset"])
    }

    @Test func aPausedSessionCantStartACircuit() {
        #expect(throws: CircuitOps.Conflict.self) {
            try CircuitOps.timer(rootId: "r", session: Self.session(Self.fixture["run"]!, paused: true), runId: "run-1", action: .start)
        }
    }

    @Test func roundsRenumberAndCascade() throws {
        let session = Self.session(Self.fixture["run"]!)
        #expect(try Self.patched(CircuitOps.removeRound(rootId: "root-1", session: session, runId: "run-1", roundId: "round-2"), session)?["rounds"]
                == Self.fixture["removeRound"]?["rounds"])
        #expect(try Self.patched(CircuitOps.cascade(rootId: "root-1", session: session, runId: "run-1", memberId: "m1", metricId: "reps", splitId: nil),
                                 session)?["rounds"] == Self.fixture["cascade"]?["rounds"])
    }

    @Test func aNewRoundHasTheServersIds() throws {
        let session = Self.session(Self.fixture["run"]!)
        let run = try Self.patched(CircuitOps.addRound(rootId: "root-1", session: session, runId: "run-1",
                                                       roundId: Self.fixture["newRoundId"]!.string!, at: Self.at), session)
        #expect(run?["rounds"]?.array?.last == Self.fixture["newRound"])
    }
}

extension CircuitOpTests {
    @Test func aNewRunHasTheServersIds() throws {
        let session: JSONValue = ["id": "session-1", "root_id": "root-1", "activity_instances": [],
                                  "attributes": ["session_data": ["sections": [["name": "Main", "items": []]]]]]
        let draft = CircuitOps.create(rootId: "root-1", session: session, definition: Self.fixture["definition"]!, sectionIndex: 0,
                                      runId: Self.fixture["createdRunId"]!.string!, at: Self.at)
        let next = draft.effects.reduce(session) { $1.apply(to: $0) ?? $0 }
        let run = try #require(CircuitOps.run(next, Self.fixture["createdRunId"]!.string!))
        #expect(run == Self.fixture["created"])
        #expect(SessionOps.instances(next).compactMap { $0["id"]?.string } == Self.fixture["createdInstanceIds"]?.array?.compactMap(\.string))
    }
}

extension CircuitOpTests {
    @Test func tagsAddAsPendingChipsAndRemoveByName() throws {
        var run = Self.fixture["run"]!.object!
        run["tags"] = [["id": "t1", "definition_id": "d1", "name": "Warm up", "color": .null, "sort_order": 0]]
        let session = Self.session(.object(run))
        let added = try Self.patched(CircuitOps.tag(rootId: "r", session: session, runId: "run-1",
                                                    data: ["definition_id": "d2", "name": "Heavy", "color": "#ff0000", "assigned": true]), session)
        #expect(added?["tags"] == Self.fixture["tagRunAdd"]?["tags"])
        let removed = try Self.patched(CircuitOps.tag(rootId: "r", session: session, runId: "run-1", data: ["name": " warm  UP ", "assigned": false]), session)
        #expect(removed?["tags"] == Self.fixture["tagRunRemove"]?["tags"])
        run["tags"] = [["id": "t1", "definition_id": "d1", "name": "Easy", "color": .null, "sort_order": 0],
                       ["id": "t2", "definition_id": "d2", "name": "Outdoor", "color": .null, "sort_order": 1]]
        let tagged = Self.session(.object(run))
        let replaced = try Self.patched(CircuitOps.tag(rootId: "r", session: tagged, runId: "run-1",
                                                       data: ["definition_id": "d3", "name": "Hard", "assigned": true], replaces: ["d1"]), tagged)
        #expect(replaced?["tags"] == Self.fixture["tagRunReplace"]?["tags"])
        let plain = Self.session(Self.fixture["run"]!)
        let round = try Self.patched(CircuitOps.tag(rootId: "r", session: plain, runId: "run-1", roundId: "round-2",
                                                    data: ["name": "Fast", "assigned": true]), plain)
        #expect(round?["rounds"]?.array?[1]["tags"] == Self.fixture["tagRoundAdd"]?["rounds"]?.array?[1]["tags"])
    }
}
