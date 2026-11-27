import FractalAPI
import Foundation
import Testing
@testable import FractalSync

/// tests/fixtures/session_op_cases.json: the web's own session helpers (client/src/offline/sessionOps.js)
/// worked these out; SessionOps must send the same requests and patch the record the same way.
@Suite("Session ops, as the web's sessionOps.js builds and applies them")
struct SessionOpTests {
    static let fixture: JSONValue = {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../..").standardized
        let data = try! Data(contentsOf: root.appending(path: "tests/fixtures/session_op_cases.json"))
        return try! JSONDecoder().decode(JSONValue.self, from: data)
    }()

    static var at: String { fixture["at"]!.string! }
    static var rootId: String { fixture["rootId"]!.string! }
    static func names(_ group: String) -> [String] { fixture[group]!.array!.compactMap { $0["name"]?.string } }
    static func entry(_ group: String, _ name: String) throws -> JSONValue {
        try #require(fixture[group]?.array?.first { $0["name"]?.string == name })
    }

    static func applied(_ draft: OpDraft, to session: JSONValue) throws -> JSONValue {
        try #require(draft.effects.reduce(session) { current, effect in effect.apply(to: current) ?? current })
    }

    @Test(arguments: SessionOpTests.names("timer"))
    func timersPatchInstancesAsTheWebDoes(_ name: String) throws {
        let entry = try Self.entry("timer", name)
        let session = try #require(entry["session"])
        let action = try #require(SessionOps.TimerAction(rawValue: entry["action"]?.string ?? ""))
        let draft = try SessionOps.timer(rootId: Self.rootId, session: session, instanceId: entry["instanceId"]!.string!,
                                         action: action, targetSeconds: entry["extraData"]?["target_duration_seconds"]?.number,
                                         switching: entry["extraData"]?["switch"]?.bool == true, at: Self.at)
        let patched = try Self.applied(draft, to: session)
        #expect(patched["activity_instances"] == entry["instances"], "\(name)")
    }

    @Test func startingWhileAnotherRunsIsAConflict() throws {
        let entry = try Self.entry("timer", "start, switching from the running one")
        #expect(throws: SessionOps.TimerConflict.self) {
            try SessionOps.timer(rootId: Self.rootId, session: entry["session"]!, instanceId: "b", action: .start, at: Self.at)
        }
    }

    @Test(arguments: SessionOpTests.names("pause"))
    func pauseAndResumePatchTheSessionAndItsInstances(_ name: String) throws {
        let entry = try Self.entry("pause", name)
        let session = try #require(entry["session"])
        let draft = entry["action"]?.string == "pause"
            ? SessionOps.pause(rootId: Self.rootId, session: session, at: Self.at)
            : SessionOps.resume(rootId: Self.rootId, session: session, at: Self.at)
        let patched = try Self.applied(draft, to: session)
        for (key, value) in entry["expected"]?.object ?? [:] { #expect(patched[key] == value, "\(name): \(key)") }
        #expect(patched["activity_instances"] == entry["instances"], "\(name)")
    }

    @Test(arguments: SessionOpTests.names("completion"))
    func completionSetsTheSameBoundaries(_ name: String) throws {
        let entry = try Self.entry("completion", name)
        let session = try #require(entry["session"])
        let draft = SessionOps.update(rootId: Self.rootId, session: session, updates: ["completed": entry["completed"]!], at: Self.at)
        let patched = try Self.applied(draft, to: session)
        for (key, value) in entry["expected"]?.object ?? [:] { #expect(patched[key] == value, "\(name): \(key)") }
    }

    @Test(arguments: SessionOpTests.names("instanceUpdate"))
    func instanceUpdatesSendTheSameRequest(_ name: String) throws {
        let entry = try Self.entry("instanceUpdate", name)
        let instance = try #require(entry["instance"])
        let session: JSONValue = ["id": "session-1", "root_id": .string(Self.rootId), "activity_instances": [instance]]
        let draft = try #require(SessionOps.updateInstance(rootId: Self.rootId, session: session, instanceId: instance["id"]!.string!,
                                                           updates: entry["updates"]?.object ?? [:]))
        #expect(draft.method == entry["method"]?.string)
        #expect(draft.path == entry["path"]?.string)
        #expect(draft.body == entry["body"], "\(name)")
    }

    @Test func instanceEditsReachEveryCopyInTheRecord() throws {
        let copy: JSONValue = ["id": "a", "completed": false]
        let session: JSONValue = [
            "id": "s", "activity_instances": [copy],
            "attributes": ["session_data": ["sections": [
                ["exercises": [copy], "items": [["type": "activity", "activity_instance_id": "a", "activity": copy]]],
            ]]],
        ]
        let patched = try Self.applied(SessionOps.timer(rootId: "r", session: session, instanceId: "a", action: .complete, at: Self.at),
                                       to: session)
        let section = patched["attributes"]?["session_data"]?["sections"]?.array?.first
        #expect(patched["activity_instances"]?.array?.first?["completed"] == true)
        #expect(section?["exercises"]?.array?.first?["completed"] == true)
        #expect(section?["items"]?.array?.first?["activity"]?["completed"] == true)
    }

    @Test func addingThenRemovingAnActivityLeavesTheSectionAsItWas() throws {
        let session: JSONValue = ["id": "s", "activity_instances": [],
                                  "attributes": ["session_data": ["sections": [["name": "Main", "items": [], "exercises": []]]]]]
        let added = try Self.applied(SessionOps.addActivity(rootId: "r", session: session, sectionIndex: 0,
                                                            definition: ["id": "d", "name": "Scales"], id: "new", at: Self.at), to: session)
        #expect(added["attributes"]?["session_data"]?["sections"]?.array?.first?["items"]?.array?.count == 1)
        #expect(SessionOps.instance(added, "new")?["name"] == "Scales")
        let removed = try Self.applied(SessionOps.removeActivity(rootId: "r", session: added, instanceId: "new"), to: added)
        #expect(removed["activity_instances"] == [])
        #expect(removed["attributes"]?["session_data"]?["sections"]?.array?.first?["items"] == [])
    }
}
