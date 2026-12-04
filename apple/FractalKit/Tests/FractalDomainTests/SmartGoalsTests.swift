import FractalAPI
import Testing
@testable import FractalDomain

@Suite("SMART goals, as the web's smartHelpers works them out")
struct SmartGoalsTests {
    @Test func theServersAnswerWinsWhereverItIs() {
        #expect(SmartGoals.isSmart(["is_smart": true]))
        #expect(SmartGoals.isSmart(["attributes": ["is_smart": true]]))
        #expect(!SmartGoals.isSmart(["is_smart": false, "attributes": ["is_smart": true]]))
    }

    @Test func withoutItTheFiveCriteriaDecide() {
        let smart: JSONValue = ["description": "Play a set", "completion_condition": "children", "deadline": "2027-01-01"]
        #expect(SmartGoals.isSmart(smart, today: "2026-12-04"))
        #expect(!SmartGoals.isSmart(["description": "Play a set", "completion_condition": "children"], today: "2026-12-04"))
        let due: JSONValue = ["description": "x", "completion_condition": "children", "deadline": "2027-01-01",
                              "review": ["status": "upcoming", "next_review_on": "2026-12-01"]]
        #expect(!SmartGoals.isSmart(due, today: "2026-12-04"), "a review that's due takes R away")
    }

    @Test func theServersStatusIsUsedWhenThereIsNoVerdict() {
        let goal: JSONValue = ["smart_status": ["specific": true, "measurable": true, "achievable": true, "relevant": true,
                                                "time_bound": true]]
        #expect(SmartGoals.isSmart(goal))
    }
}
