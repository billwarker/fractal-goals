import FractalAPI
import Foundation
import Testing
@testable import FractalFeatures

@Suite("The Sessions page's cards, as SessionCardExpanded and ActivityCard show them")
struct SessionCardTests {
    static let tempo: JSONValue = ["id": "tempo", "name": "Tempo", "unit": "bpm", "is_multiplicative": true]
    static let reps: JSONValue = ["id": "reps", "name": "Reps", "unit": "reps", "is_multiplicative": true]

    static func set(_ tempo: Double, _ reps: Double) -> JSONValue {
        ["metrics": [["metric_id": "tempo", "value": .number(tempo)], ["metric_id": "reps", "value": .number(reps)]]]
    }

    /// The showcase's scale practice: 162×4, 166×5, 170×6.
    @Test func setsTotalAndYieldAsTheWebDoes() {
        let result = ProgressAggregations.compute(sets: [Self.set(162, 4), Self.set(166, 5), Self.set(170, 6)],
                                                  definitions: [Self.tempo, Self.reps])
        #expect(result.totalYield == 2498)
        #expect(result.yieldPerSet.map(\.yield) == [648, 830, 1020])
        #expect(result.bestSetIndex == 2)
        #expect(result.bestSetYield == 1020)
        #expect(result.additiveTotals == ["tempo": 498, "reps": 15])
    }

    @Test func theBestSetFollowsTheAnchorMetricThenTheOthers() {
        let weight: JSONValue = ["id": "w", "name": "Weight", "unit": "kg", "is_best_set_metric": true]
        let count: JSONValue = ["id": "c", "name": "Reps", "unit": "", "is_additive": false]
        let sets: [JSONValue] = [
            ["metrics": [["metric_id": "w", "value": 80], ["metric_id": "c", "value": 5]]],
            ["metrics": [["metric_id": "w", "value": "80"], ["metric_id": "c", "value": 8]]],
            ["metrics": [["metric_id": "w", "value": 70], ["metric_id": "c", "value": 12]]],
        ]
        let result = ProgressAggregations.compute(sets: sets, definitions: [weight, count])
        #expect(result.bestSetIndex == 1)
        #expect(result.additiveTotals == ["w": 230])
        #expect(ProgressAggregations.format(2.25) == "2.3" || ProgressAggregations.format(2.25) == "2.2")
        #expect(ProgressAggregations.format(4.0) == "4")
    }

    @Test func anActivityCardShowsSetsYieldsAndTotals() {
        let definition: JSONValue = ["id": "scale", "name": "Scale practice", "group_id": "g2",
                                     "metric_definitions": [Self.tempo, Self.reps]]
        let groups: [JSONValue] = [["id": "g1", "name": "Technique"], ["id": "g2", "name": "Scales", "parent_id": "g1"]]
        let activity: JSONValue = ["type": "activity", "instance_id": "i1", "name": "Scale practice", "completed": true,
                                   "duration_seconds": 660, "sets": [Self.set(162, 4), Self.set(166, 5), Self.set(170, 6)]]
        let stats: JSONValue = ["activity_durations": ["scale": ["sample_count": 4, "average_duration_seconds": 690]]]
        let card = ActivityCardContent(activity: activity, definition: definition, groups: groups, stats: stats, rootDeltaMode: nil)
        #expect(card.group == "Technique - Scales")
        #expect(card.average == "12m")
        #expect(card.duration == "11:00")
        #expect(card.sets.map(\.yield) == ["648", "830", "1020"])
        #expect(card.sets[0].metrics.map(\.value) == ["162 bpm", "4 reps"])
        #expect(card.summary.map { "\($0.label) \($0.value)" } == ["Yield: 2498", "Best S3: 1020", "Total Tempo: 498 bpm",
                                                                    "Total Reps: 15 reps"])
    }

    @Test func progressHintsReadAsTheWebsDo() {
        let comparison: JSONValue = ["metric_comparisons": [[
            "metric_id": "tempo", "pct_change": 2.5, "improved": true, "delta": 4,
            "set_comparisons": [["set_index": 0, "previous_value": 158, "pct_change": 2.53, "improved": true, "delta": 4]],
        ]]]
        #expect(ProgressHint.text(metricId: "tempo", comparison: comparison, mode: "percent")?.label == "(▲2.5%)")
        #expect(ProgressHint.text(metricId: "tempo", setIndex: 0, comparison: comparison, mode: "absolute")?.label == "(+4)")
        #expect(ProgressHint.text(metricId: "tempo", setIndex: 1, comparison: comparison, mode: "percent") == nil)
        #expect(ProgressHint.total(current: 2498, previous: 2453, mode: "percent")?.label == "(▲1.8%)")

        let pending: JSONValue = ["metric_comparisons": [[
            "metric_definition_id": "form", "current_value": .null, "previous_value": 8,
            "delta": .null, "pct_change": .null,
        ]]]
        #expect(ProgressHint.text(metricId: "form", comparison: pending, mode: "percent", completed: false)?.label == "(last 8)")

        let timelineItem: JSONValue = [
            "type": "activity",
            "session_template_color": "#2E7D32",
            "metric_values": [["metric_definition_id": "form", "name": "Form", "value": 8, "unit": "Rating"]],
            "progress_comparison": ["metric_comparisons": [[
                "metric_definition_id": "form", "current_value": 8, "previous_value": 9,
                "pct_change": -11.1, "regressed": true, "delta": -1,
            ]]],
        ]
        #expect(SessionCardContent.templateColor(timelineItem) == "#2E7D32")
        let card = ActivityCardContent(activity: timelineItem, definition: nil, groups: [], stats: nil, rootDeltaMode: nil)
        #expect(card.singleMetrics.first?.name == "Form")
        #expect(card.singleMetrics.first?.value == "8 Rating")
        #expect(card.singleMetrics.first?.hint == "(▼11.1%)")
        #expect(card.singleMetrics.first?.improved == false)
    }

    @Test func aSessionCardReadsItsRecord() {
        let session: JSONValue = [
            "id": "s", "name": "Daily practice", "total_duration_seconds": 2100,
            "completed": true, "session_start": "2026-11-25T13:30:00Z", "session_end": "2026-11-25T14:05:00Z",
            "attributes": ["updated_at": "2026-11-25T23:04:00Z", "session_data": [
                "template_name": "Daily practice", "template_color": "#4A90E2",
                "sections": [["name": "Practice", "duration_minutes": 30, "items": [
                    ["type": "activity", "activity": ["name": "Scale practice", "duration_seconds": 660, "instance_id": "i1"]],
                    ["type": "activity", "activity": ["name": "Transcription", "duration_seconds": 1320, "instance_id": "i2"]],
                ]], ["name": "Cool down", "duration_minutes": 5, "items": []]],
            ]],
            "completed_goals": [["id": "b", "name": "Beta", "type": "ImmediateGoal"],
                                ["id": "a", "name": "Alpha", "type": "MidTermGoal"]],
        ]
        let card = SessionCardContent(session: session)
        #expect(card.duration == "0:35")
        #expect(card.templateName == "Daily practice")
        #expect(card.completedGoals.map { $0["id"]?.string } == ["a", "b"])
        guard case .sections(let sections, _) = card.body else { Issue.record("Expected sections"); return }
        #expect(sections.map(\.duration) == ["33:00", "5 min (planned)"])
        let utc = TimeZone(identifier: "UTC")!
        #expect(SessionCardContent.cardDate(card.start, timeZone: utc) == "Nov 25, 2026, 01:30 PM")
        #expect(SessionCardContent.cardDate("2026-11-25", timeZone: utc) == "Nov 25, 2026")
    }

    @Test func aQuickSessionListsItsActivitiesAndHasNoDurationUntilItEnds() {
        let session: JSONValue = [
            "id": "q", "name": "Quick Session", "session_start": "2026-11-23T02:15:00Z",
            "attributes": ["session_data": ["session_type": "quick", "activity_ids": ["i2", "i1"]]],
            "activity_instances": [["id": "i1", "name": "Transcription", "activity_definition_id": "t"],
                                   ["id": "i2", "name": "", "activity_definition_id": "c"]],
        ]
        let card = SessionCardContent(session: session)
        #expect(card.isQuick)
        #expect(card.duration == "-")
        guard case .quick(let activities) = card.body else { Issue.record("Expected a quick session"); return }
        #expect(activities.map { $0["name"]?.string } == ["Activity", "Transcription"])
        #expect(activities.map { $0["activity_id"]?.string } == ["c", "t"])
    }

    @Test func theQueryKeepsNinetyDaysNewestFirst() {
        let now = ISO8601DateFormatter().date(from: "2026-11-26T12:00:00Z")!
        let sessions: [JSONValue] = [
            ["id": "old", "session_start": "2026-07-01T10:00:00Z"],
            ["id": "a", "session_start": "2026-11-20T10:00:00Z"],
            ["id": "b", "session_start": "2026-11-25T10:00:00.123Z"],
        ]
        let context = SessionQuery.Context(timeZone: TimeZone(identifier: "UTC")!, now: now)
        #expect(SessionQuery().apply(sessions, context: context).compactMap { $0["id"]?.string } == ["b", "a"])
    }
}
