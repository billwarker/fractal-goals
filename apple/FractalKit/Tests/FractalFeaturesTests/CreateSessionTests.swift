import FractalAPI
import FractalDomain
import FractalSync
import Foundation
import Testing
@testable import FractalFeatures

/// Create Session against cases the web's own helpers wrote (client/scripts/export-shared-model-cases.mjs).
@Suite("Create Session, as the web builds its sessions and quick sessions")
struct CreateSessionTests {
    static let cases = SharedModelCaseTests.load("create_session_cases.json")

    @Test func aTemplateStartsTheSessionTheWebStarts() {
        let template = Self.cases["template"] ?? [:]
        #expect(CreateSessionModel.payload(template: template, programContext: nil, goalIds: [], start: "2026-11-30T10:00:00.000Z")
                == Self.cases["template_payload"])
        #expect(CreateSessionModel.payload(template: template, programContext: Self.cases["program_day"],
                                           goalIds: ["g1", "g2"], start: "2026-11-30T10:00:00.000Z") == Self.cases["program_payload"])
    }

    @Test func aQuickSessionSendsWhatTheWebSends() {
        var draft = QuickDraft()
        draft.startedAt = Self.cases["quick_draft"]?["startedAt"]?.string
        draft.items = (Self.cases["quick_draft"]?["items"]?.array ?? []).enumerated().map { index, item in
            QuickDraft.Item(id: "k\(index)", activityId: item["activity_definition_id"]?.string ?? "", name: "",
                            hasSets: item["has_sets"]?.bool == true, value: item["value"] ?? .null, previous: nil)
        }
        #expect(draft.payload == Self.cases["quick_payload"])
    }

    @Test func recentQuickSessionsAndRecordedValuesReadAsTheWebs() {
        let sessions = Self.cases["quick_sessions"]?.array ?? []
        #expect(QuickDraft.distinct(sessions, limit: 5).compactMap { $0["id"]?.string }
                == (Self.cases["distinct"]?.array ?? []).compactMap(\.string))
        for item in Self.cases["recorded"]?.array ?? [] {
            #expect(QuickDraft.recorded(item["instance"] ?? [:]) == SharedModelCaseTests.optional(item["output"]), "\(item)")
        }
    }

    @Test func aDraftHoldsTwentyActivitiesAndStartsWithItsFirst() {
        var draft = QuickDraft()
        let definition: JSONValue = ["id": "a", "name": "Scales", "has_sets": true]
        draft.add([(definition, ["sets": [["metrics": []], ["metrics": []]]])], at: "2026-11-30T09:00:00Z")
        #expect(draft.startedAt == "2026-11-30T09:00:00Z")
        #expect(draft.items.first?.value["sets"]?.array?.count == 2)
        draft.add(Array(repeating: (definition, nil), count: 30), at: "later")
        #expect(draft.items.count == QuickDraft.maxActivities && draft.startedAt == "2026-11-30T09:00:00Z")
    }

    @Test func offlineStartChoosesEveryIdAndKeepsTheBodyTheServerReads() throws {
        let template: JSONValue = ["id": "t1", "template_data": ["sections": [["name": "Main", "items": [
            ["type": "activity", "activity_definition_id": "a1", "item_key": "k1",
             "prescription": ["schema": 1, "tags": ["tag1"], "sets": [["metrics": []], ["metrics": [], "tags": ["tag2"]]]]],
        ]]]]]
        let payload = CreateSessionModel.payload(template: template, programContext: nil, goalIds: [], start: "2026-11-30T10:00:00Z")
        let instanceId = "7d5e0c1a-1111-4a2b-9c3d-000000000001"
        var ids = [instanceId].makeIterator()
        let op = try #require(SessionStart.offline(
            rootId: "r", template: template, payload: payload,
            definitions: ["a1": ["id": "a1", "name": "Scales", "has_sets": true]], circuits: [:],
            tags: ["tag1": ["id": "tag1", "name": "warm"], "tag2": ["id": "tag2", "name": "fast"]], groupNames: [:],
            sessionId: "s1", newId: { ids.next() ?? "x" }, at: "2026-11-30T10:00:00Z"))
        #expect(op.kind == "session.start" && op.path == "r/sessions" && op.creates == ["s1", instanceId])
        #expect(op.body?["id"] == "s1" && op.body?["session_data"]?["sections"]?.array?.first?["items"]?.array?.first?["instance_id"] == .string(instanceId))
        let session = try #require(op.effects.first)
        #expect(session.type == "session" && session.id == "s1")
        guard case .replace(let record) = session.edits.first else { Issue.record("a replacing effect"); return }
        let instance = record["activity_instances"]?.array?.first
        #expect(instance?["tags"]?.array?.compactMap { $0["name"]?.string } == ["warm"])
        #expect(instance?["sets"]?.array?.map { $0["id"]?.string } == [0, 1].map { CircuitIds.plannedSetId(instance: instanceId, index: $0) })
        #expect(instance?["sets"]?.array?.last?["effective_tags"]?.array?.count == 2)
        // Unknown activities can't start offline.
        #expect(SessionStart.offline(rootId: "r", template: template, payload: payload, definitions: [:], circuits: [:], tags: [:],
                                     groupNames: [:]) == nil)
    }
}

/// CreateSession waits for its page data (useCreateSessionPageData's `loading`) before picking a default source,
/// so the template list doesn't show and then vanish once programs arrive.
@Suite("Create Session's default source waits for its data")
@MainActor
struct CreateSessionLoadingTests {
    @Test func noDefaultUntilTemplatesProgramsAndDaysHaveArrived() async {
        let app = AppModel(configuration: APIConfiguration(baseURL: URL(string: "https://api.test")!, build: 1, deviceName: "iPhone"),
                           credentials: MemoryCredentialStore(), directory: FileManager.default.temporaryDirectory)
        let model = CreateSessionModel(app: app, rootId: "r1")
        #expect(!model.sourcesLoaded)
        await model.observe()
        // Signed out there's nothing to start from, and nothing left to wait for: a quick session.
        #expect(model.sourcesLoaded)
        #expect(model.defaultSource == .quick)
    }
}
