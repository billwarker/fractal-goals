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
}
