import FractalAPI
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
