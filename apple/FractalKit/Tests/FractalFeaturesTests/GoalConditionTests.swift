import FractalAPI
import Foundation
import Testing
@testable import FractalFeatures

@Suite("A goal's activity threshold, as goalConditions.js and the server judge it")
struct GoalConditionTests {
    static let activity: JSONValue = [
        "id": "bench", "name": "Bench Press", "has_sets": true,
        "metric_definitions": [["id": "weight", "name": "Weight", "unit": "lbs"], ["id": "reps", "name": "Reps", "unit": ""]],
    ]

    struct Fixture: Decodable { let cases: [Case] }
    struct Case: Decodable { let name: String; let condition: JSONValue; let message: String }

    static let cases: [Case] = {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../..").standardized
        let data = try! Data(contentsOf: root.appending(path: "tests/fixtures/goal_condition_validation_cases.json"))
        return try! JSONDecoder().decode(Fixture.self, from: data).cases
    }()

    @Test(arguments: GoalConditionTests.cases.map(\.name))
    func rejectsWhatTheServerRejectsInItsWords(_ name: String) throws {
        let item = try #require(Self.cases.first { $0.name == name })
        var condition = item.condition.object ?? [:]
        condition["activity_definition_id"] = "bench"
        let draft = try #require(GoalCondition.toDraft(.object(condition)))
        #expect(GoalCondition.validate(draft, activity: Self.activity).values.contains(item.message))
    }

    @Test func aDraftBecomesItsPayloadAndSentence() {
        var draft = GoalCondition.createDraft(Self.activity)
        draft.minSets = "3"
        draft.rules = [.init(metricId: "weight", op: ">=", value: "225")]
        #expect(GoalCondition.validate(draft, activity: Self.activity).isEmpty)
        let payload = GoalCondition.payload(draft)
        #expect(payload["min_sets"] == 3)
        #expect(payload["rules"]?.array?.first?["value"] == 225)
        #expect(GoalCondition.describe(payload, activity: Self.activity) == "Bench Press: at least 3 sets of Weight ≥ 225 lbs within one session")
        let consistency = GoalCondition.changeKind(draft, to: "consistency", activity: Self.activity)
        var times = consistency
        times.requiredCount = "4"
        times.consecutive = true
        #expect(GoalCondition.describe(GoalCondition.payload(times), activity: Self.activity)
                == "Bench Press: 4 sessions in a row with at least 3 sets of Weight ≥ 225 lbs")
    }
}

@Suite("What saving the goal form sends, as goalFormPayload.js decides")
struct GoalFormTests {
    @Test func onlyChangesGoAndPairsTravelTogether() {
        let goal: JSONValue = ["id": "g", "name": "Scales", "description": "All keys", "deadline": "2027-01-11",
                               "completion_condition": "manual", "review_cadence_value": 2, "review_cadence_unit": "weeks",
                               "attributes": ["parent_id": "r"]]
        let start = GoalFormValues(goal: goal)
        #expect(start.deadline == "2027-01-11")
        var edited = start
        edited.name = "Scales daily"
        #expect(edited.changes(from: start, usesReviews: true) == ["name": "Scales daily"])
        edited.reviewCadence = .init(value: 3, unit: "weeks")
        let cadence = edited.changes(from: start, usesReviews: true)
        #expect(cadence["review_cadence_value"] == 3)
        #expect(cadence["review_cadence_unit"] == "weeks")
        edited = start
        edited.completionCondition = "children"
        #expect(edited.changes(from: start, usesReviews: false) == ["completion_condition": "children"])
    }
}

@Suite("A goal's timeline, as goalTimelineViewModel.js words it")
struct GoalTimelineTests {
    @Test func eventsReadAsTheWebsDo() {
        let completion = GoalTimelineEntry(["event_type": "goal.completed", "type": "child_goal", "relationship": "descendant",
                                            "payload": ["goal_name": "Guide tones in C", "type": "ImmediateGoal", "level_name": "Immediate Goal"]])
        #expect(completion.goalTitle?.action == "Completed")
        #expect(completion.goalTitle?.level == "Immediate")
        #expect(completion.contextText == nil)
        #expect(completion.eventLabel == "")
        let association = GoalTimelineEntry(["event_type": "activity.associated", "relationship": "parent_inherited",
                                             "source_goal_name": "Harmony", "payload": ["activity_name": "Scales"]])
        #expect(association.title == "Associated activity: Scales")
        #expect(association.eventLabel == "Activity association")
        #expect(association.contextText == "inherited from parent: Harmony")
        let activity = GoalTimelineEntry(["event_type": "activity.completed", "subtitle": "Daily practice",
                                          "payload": ["name": "Scales", "duration_seconds": 3900, "metrics": [["name": "Tempo", "value": 162, "unit": "bpm"]]]])
        #expect(activity.duration == "1h 5m")
        #expect(activity.metrics == ["Tempo: 162 bpm"])
        #expect(activity.activityInstance?["session_name"] == "Daily practice")
        #expect([0, 1, 2, 3, 6, 7].map { GoalTimelineModel.level(activities: Double($0)) } == [0, 1, 2, 2, 3, 4])
    }
}

/// client/src/utils/goalConditionSeries.js buildConditionSeries.
@Suite("The threshold chart's series, as the web builds it")
struct GoalConditionSeriesTests {
    let activity: JSONValue = ["metric_definitions": [["id": "reps", "name": "Reps", "unit": "reps"], ["id": "kg", "name": "Weight"]],
                               "yield_metric_ids": ["reps", "kg"]]
    func instance(_ id: String, _ date: String, _ sets: [[Double]]) -> JSONValue {
        ["id": .string(id), "session_date": .string(date),
         "sets": .array(sets.map { ["metrics": [["metric_id": "reps", "value": .number($0[0])], ["metric_id": "kg", "value": .number($0[1])]]] })]
    }

    @Test func cumulativeTotalsRunOnInDateOrder() {
        let condition: JSONValue = ["kind": "cumulative", "measure": "metric", "metric_definition_id": "reps", "target_value": 50, "operator": ">="]
        let built = GoalConditionSeries.build(condition: condition,
                                              instances: [instance("b", "2026-11-02T10:00:00Z", [[5, 10]]), instance("a", "2026-11-01T10:00:00Z", [[3, 10], [4, 10]])],
                                              activity: activity)
        #expect(built.points.map(\.instanceId) == ["a", "b"])
        #expect(built.series.first?.data == [7, 12])
        #expect(built.series.first?.threshold == 50)
        #expect(built.series.first?.unit == "reps")
    }

    @Test func consistencyCountsQualifyingSessions() {
        let condition: JSONValue = ["kind": "consistency", "required_count": 3, "rules": [["metric_definition_id": "reps", "operator": ">=", "value": 5]]]
        let built = GoalConditionSeries.build(condition: condition,
                                              instances: [instance("a", "2026-11-01T10:00:00Z", [[6, 1]]), instance("b", "2026-11-02T10:00:00Z", [[2, 1]]),
                                                          instance("c", "2026-11-03T10:00:00Z", [[5, 1]])], activity: activity)
        #expect(built.series.first?.data == [1, 1, 2])
    }

    @Test func topSetYield() {
        let condition: JSONValue = ["kind": "single_session", "measure": "set_yield", "set_aggregate": "top", "operator": ">=", "target_value": 100]
        let built = GoalConditionSeries.build(condition: condition, instances: [instance("a", "2026-11-01T10:00:00Z", [[5, 10], [8, 10]])], activity: activity)
        #expect(built.series.first?.data == [80])
    }
}
