import FractalAPI
import Testing
@testable import FractalFeatures

/// client/src/utils/prescriptionModel.js and sessionPlanDraft.js.
@Suite("Planned values and plan items, as the web's Days tab edits them")
struct SessionPlanTests {
    @Test func emptyPrescriptionsDropAway() {
        #expect(Prescription.normalize(["notes": "  ", "metrics": []]) == nil)
        #expect(Prescription.withNotes(nil, " Go easy ") == ["schema": 1, "notes": "Go easy"])
    }

    @Test func setsRepeatTheLastAndValuesClearWhenBlank() {
        let one = Prescription.withSetValue(nil, set: 0, metricId: "reps", splitId: nil, to: 8)
        let two = Prescription.withAddedSet(one)
        #expect(two?["sets"]?.array?.count == 2)
        #expect(Prescription.entry(two?["sets"]?.array?[1]["metrics"]?.array ?? [], metricId: "reps", splitId: nil) == 8)
        #expect(Prescription.summary(two) == "2 sets")
        let cleared = Prescription.withFlatValue(["schema": 1, "metrics": [["metric_id": "kg", "split_id": .null, "value": 20]]],
                                                 metricId: "kg", splitId: nil, to: nil)
        #expect(cleared == nil)
    }

    @Test func itemsAddMoveAndRemoveWithinTheirSection() {
        let sections: [JSONValue] = [["name": "Warm up", "items": [["type": "activity", "name": "A"], ["type": "activity", "name": "B"]]]]
        let added = PlanDraft.add(sections, section: 0, activity: ["id": "c", "name": "C"], key: "k")
        #expect(added[0]["items"]?.array?.last == ["type": "activity", "activity_definition_id": "c", "name": "C", "item_key": "k", "added_in_plan": true])
        let moved = PlanDraft.move(added, section: 0, item: 0, by: 1)
        #expect(moved[0]["items"]?.array?.compactMap { $0["name"]?.string } == ["B", "A", "C"])
        #expect(PlanDraft.remove(moved, section: 0, item: 2)[0]["items"]?.array?.count == 2)
    }

    @Test func dayConditionsRoundTripTheirPayload() {
        let day: JSONValue = ["name": "Practice", "templates": [["id": "t1"]], "activity_conditions": [
            ["activity_definition_id": "scales", "is_required": false, "tag_ids": ["fast"], "tag_match": "exact"],
            ["activity_definition_id": "gone", "activity_deleted": true],
        ]]
        let values = ProgramCalendarModel.DayValues(day: day)
        #expect(values.conditions.count == 1)
        #expect(values.itemCount == 2)
        #expect(values.payload["activity_conditions"] == [["activity_definition_id": "scales", "is_required": false, "tag_ids": ["fast"], "tag_match": "exact"]])
    }
}
