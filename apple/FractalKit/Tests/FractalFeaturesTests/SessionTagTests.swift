import FractalAPI
import FractalSync
import Foundation
import Testing
@testable import FractalFeatures

/// client/src/utils/tagPickerOptions.js toggleTagSelection.
@Suite("Choosing tags, as the web's tag picker does")
struct SessionTagTests {
    let families: [JSONValue] = [["id": "mood", "single_select": true], ["id": "gear", "single_select": false]]
    let catalog: [JSONValue] = [["id": "calm", "family_id": "mood"], ["id": "tired", "family_id": "mood"],
                                ["id": "metronome", "family_id": "gear"], ["id": "amp", "family_id": "gear"]]

    @Test func aSingleSelectFamilyKeepsOneTag() {
        let next = SessionDetailModel.toggle(["calm", "amp"], tag: catalog[1], families: families, catalog: catalog)
        #expect(next == ["amp", "tired"])
    }

    @Test func otherFamiliesAddAndRemove() {
        #expect(SessionDetailModel.toggle(["amp"], tag: catalog[2], families: families, catalog: catalog) == ["amp", "metronome"])
        #expect(SessionDetailModel.toggle(["amp", "metronome"], tag: catalog[3], families: families, catalog: catalog) == ["metronome"])
    }
}

/// client/src/utils/carriedNotes.js and NoteCard's carry-forward label.
@Suite("Notes carried to next time, as the web picks them out")
struct CarriedNoteTests {
    let carried: JSONValue = [
        "pending": [["id": "a", "activity_definition_id": "scales", "context_type": "activity_instance"],
                    ["id": "b", "context_type": "session"]],
        "delivered": [["id": "c", "carried_into_instance_id": "i1"], ["id": "d", "carried_into_session_id": "s1"]],
    ]

    @Test func forAnInstanceAndForTheSession() {
        let instance: JSONValue = ["id": "i1", "activity_definition_id": "scales"]
        #expect(SessionDetailModel.carried(carried, instance: instance).compactMap { $0["id"]?.string } == ["c", "a"])
        #expect(SessionDetailModel.carried(carried, sessionId: "s1").compactMap { $0["id"]?.string } == ["d", "b"])
    }

    @Test func labels() {
        #expect(SessionDetailModel.carryLabel(["carry_forward": "pending", "activity_definition_name": "Scales"]) == "Pinned to next Scales")
        #expect(SessionDetailModel.carryLabel(["carry_forward": "delivered", "context_type": "session"]) == "Carried to next session")
        #expect(!SessionDetailModel.canCarry(["carry_forward": "delivered", "context_type": "session"]))
    }
}

/// CircuitRunCard selection: run, round, and member highlight mutually exclusively with standalone activities.
@Suite("Circuit run, round, and member selection")
@MainActor
struct CircuitSelectionTests {
    @Test func runRoundMemberAndActivitySelectionAreMutuallyExclusive() {
        let app = AppModel(configuration: APIConfiguration(baseURL: URL(string: "https://api.test")!, build: 1, deviceName: "iPhone"),
                           credentials: MemoryCredentialStore(), directory: FileManager.default.temporaryDirectory)
        let model = SessionDetailModel(app: app, rootId: "r1", sessionId: "s1")

        model.selectActivity("inst-1", setIndex: 0)
        #expect(model.selectedInstanceId == "inst-1")
        #expect(model.selectedSetIndex == 0)
        #expect(model.selectedCircuitItem == nil)

        model.selectCircuitRun("run-1")
        #expect(model.selectedCircuitItem == SessionDetailModel.CircuitSelection.run(runId: "run-1"))
        #expect(model.selectedInstanceId == nil)
        #expect(model.selectedSetIndex == nil)

        model.selectCircuitRound(runId: "run-1", roundId: "round-2")
        #expect(model.selectedCircuitItem == SessionDetailModel.CircuitSelection.round(runId: "run-1", roundId: "round-2"))
        #expect(model.selectedInstanceId == nil)

        model.selectCircuitMember(runId: "run-1", memberId: "mem-3", instanceId: "inst-3", setIndex: 1)
        #expect(model.selectedCircuitItem == SessionDetailModel.CircuitSelection.member(runId: "run-1", memberId: "mem-3", instanceId: "inst-3", setIndex: 1))
        #expect(model.selectedInstanceId == "inst-3")
        #expect(model.selectedSetIndex == 1)

        model.selectActivity("inst-2")
        #expect(model.selectedCircuitItem == nil)
        #expect(model.selectedInstanceId == "inst-2")
        #expect(model.selectedSetIndex == nil)
    }

    @Test func circuitNoteTargetFollowsSelectedRunRoundOrMember() {
        let app = AppModel(configuration: APIConfiguration(baseURL: URL(string: "https://api.test")!, build: 1, deviceName: "iPhone"),
                           credentials: MemoryCredentialStore(), directory: FileManager.default.temporaryDirectory)
        let model = SessionDetailModel(app: app, rootId: "r1", sessionId: "s1")
        let run: JSONValue = [
            "id": "run-1",
            "name": "Warmup Circuit",
            "slots": [
                ["id": "slot-1", "activity_name": "Push-ups", "activity_definition_id": "def-1", "activity_instance_id": "inst-1"],
            ],
            "rounds": [
                [
                    "id": "round-1",
                    "round_number": 1,
                    "members": [
                        ["id": "mem-1", "circuit_run_slot_id": "slot-1", "activity_instance_id": "inst-1", "activity_set_id": "set-1", "sort_order": 0],
                    ],
                ],
            ],
        ]

        let defaultTarget = model.circuitNoteTarget(for: run)
        #expect(defaultTarget.kind == "circuit")
        #expect(defaultTarget.placeholder == "Add a note...")
        #expect(defaultTarget.fields["context_type"] == "circuit_run")
        #expect(defaultTarget.fields["context_id"] == "run-1")

        model.selectCircuitRound(runId: "run-1", roundId: "round-1")
        let roundTarget = model.circuitNoteTarget(for: run)
        #expect(roundTarget.kind == "round")
        #expect(roundTarget.placeholder == "Add a note about Round 1...")
        #expect(roundTarget.fields["context_type"] == "circuit_round")
        #expect(roundTarget.fields["context_id"] == "round-1")

        model.selectCircuitMember(runId: "run-1", memberId: "mem-1", instanceId: "inst-1", setIndex: 0)
        let memberTarget = model.circuitNoteTarget(for: run)
        #expect(memberTarget.kind == "set")
        #expect(memberTarget.placeholder == "Note for Push-ups · Set #1...")
        #expect(memberTarget.fields["context_type"] == "activity_instance")
        #expect(memberTarget.fields["activity_set_id"] == "set-1")
    }
}

/// The target duration field's "Avg 11m".
@Suite("An activity's average duration in a session")
struct ActivityAverageTests {
    let summary: JSONValue = ["summary_by_activity": [
        "scales": ["duration_sample_count": 4, "average_duration_seconds": 690],
        "once": ["duration_sample_count": 1, "average_duration_seconds": 300],
    ]]

    @Test func aSessionTheServerHasNotSeenUsesTheFractalsAverages() {
        let unsent: JSONValue = ["template": [:], "activity_durations": [:]]
        #expect(SessionDetailModel.average(activity: "scales", stats: unsent, summary: summary) == "12m")
        #expect(SessionDetailModel.average(activity: "scales", stats: nil, summary: summary) == "12m")
    }

    @Test func anActivityAddedSinceTheSessionWasReadHasOneToo() {
        let stats: JSONValue = ["activity_durations": ["chords": ["sample_count": 3, "average_duration_seconds": 120]]]
        #expect(SessionDetailModel.average(activity: "chords", stats: stats, summary: summary) == "2m")
        #expect(SessionDetailModel.average(activity: "scales", stats: stats, summary: summary) == "12m")
    }

    @Test func oneCompletionIsNotAnAverage() {
        #expect(SessionDetailModel.average(activity: "once", stats: nil, summary: summary) == nil)
        #expect(SessionDetailModel.average(activity: "new", stats: nil, summary: nil) == nil)
    }
}
