import FractalAPI
import Foundation
import Testing
@testable import FractalFeatures

@Suite("The Notes query, as note_filter_spec.py and note_feed.py answer it")
struct NoteQueryTests {
    static let notes: [JSONValue] = [
        ["id": "1", "context_type": "session", "content": "Locked in the lockout drill", "created_at": "2026-11-25T10:00:00Z",
         "activity_definition_id": "scales"],
        ["id": "2", "context_type": "goal", "goal_id": "g", "content": "Guide tones finally clicked", "created_at": "2026-11-22T10:00:00Z"],
        ["id": "3", "context_type": "program", "content": "Winter block plan", "created_at": "2026-11-22T12:00:00Z",
         "attachments": [["name": "lock chart.pdf"]]],
    ]
    static let activities: [String: JSONValue] = ["scales": ["id": "scales", "group_id": "technique"]]
    static let utc = TimeZone(identifier: "UTC")!

    func ids(_ query: NoteQuery, saved: [JSONValue] = []) -> [String] {
        query.apply(Self.notes, saved: saved, activities: Self.activities, timeZone: Self.utc).compactMap { $0["id"]?.string }
    }

    @Test func searchNeedsEveryWordOrPhraseInTheTextOrAnAttachmentsName() {
        var query = NoteQuery()
        query.text = "lock"
        #expect(ids(query) == ["1", "3"])
        query.text = "\"guide tones\" clicked"
        #expect(ids(query) == ["2"])
        #expect(NoteFilterSpec.terms("a \"b c\"  d") == ["a", "b c", "d"])
    }

    @Test func categoriesGoalsAndActivitiesNarrowTheFeed() {
        var query = NoteQuery()
        query.categories = ["goals", "programs"]
        #expect(ids(query) == ["2", "3"])
        query = NoteQuery()
        query.goalIds = ["g"]
        #expect(ids(query) == ["2"])
        query = NoteQuery()
        query.activityIds = ["scales"]
        #expect(ids(query) == ["1"])
    }

    @Test func savedFiltersMatchTogetherAndEqualsIsAWholeWord() {
        let saved: [JSONValue] = [
            ["id": "f1", "spec": ["conditions": [["op": "equals", "value": "lock"]]]],
            ["id": "f2", "spec": ["conditions": [["op": "equals", "value": "lockout"], ["op": "contains", "value": "winter"]],
                                  "match": "any"]],
            ["id": "f3", "spec": ["activity_group_ids": ["technique"]]],
        ]
        var query = NoteQuery()
        query.savedFilterIds = ["f1"]
        #expect(ids(query, saved: saved) == ["3"])
        query.savedFilterIds = ["f2"]
        #expect(ids(query, saved: saved) == ["1", "3"])
        query.savedFilterIds = ["f2", "f3"]
        #expect(ids(query, saved: saved) == ["1"])
    }

    @Test func aDayNarrowsTheFeedButNotItsHeatmap() {
        var query = NoteQuery()
        query.day = "2026-11-22"
        #expect(ids(query) == ["2", "3"])
        let now = ISO8601DateFormatter().date(from: "2026-11-26T12:00:00Z")!
        let map = query.heatmap(Self.notes, saved: [], activities: Self.activities, timeZone: Self.utc, now: now)
        #expect(map.rangeStart == "2026-11-22")
        #expect(map.rangeEnd == "2026-11-26")
        #expect(map.totalSessions == 3)
    }
}

@Suite("A goal's Notes tab, as filter_goal_notes chooses")
struct GoalNoteScopeTests {
    @Test func aGoalShowsItsNotesAndItsActivitiesNotes() {
        let sources = NoteDisplaySources(
            sessions: ["s": ["id": "s", "activity_instances": [
                ["id": "i1", "activity_definition_id": "scales"],
                ["id": "i2", "activity_definition_id": "ear", "associated_goal_ids": ["g"]],
                ["id": "i3", "activity_definition_id": "comping"],
            ]]],
            goals: ["g": ["id": "g", "attributes": ["associated_activity_ids": ["scales"]]],
                    "child": ["id": "child", "attributes": ["parent_id": "g"]]],
            activities: ["scales": ["id": "scales"], "ear": ["id": "ear"], "comping": ["id": "comping"]])
        let notes: [JSONValue] = [
            ["id": "own", "context_type": "goal", "goal_id": "g"],
            ["id": "childs", "context_type": "goal", "goal_id": "child"],
            ["id": "scales", "context_type": "activity_instance", "activity_instance_id": "i1"],
            ["id": "linked", "context_type": "activity_instance", "activity_instance_id": "i2"],
            ["id": "other", "context_type": "activity_instance", "activity_instance_id": "i3"],
            ["id": "session", "context_type": "session", "goal_id": "g"],
        ]
        var scope = GoalNoteScope(goalId: "g")
        let ids = { scope.filter(notes, sources: sources, groups: []).compactMap { $0["id"]?.string } }
        #expect(ids() == ["own", "scales", "linked"])
        scope.includeDescendants = true
        #expect(ids() == ["own", "childs", "scales", "linked"])
        scope.includeActivityNotes = false
        #expect(ids() == ["own", "childs"])
    }

    @Test func linkedActivitiesNotesStartWhenTheGoalWasCreated() {
        func ids(goals: [String: JSONValue], of goalId: String, descendants: Bool = false, linkedByHand: Bool = false) -> [String] {
            let sources = NoteDisplaySources(
                sessions: ["s": ["id": "s", "activity_instances": [
                    ["id": "i", "activity_definition_id": "scales", "associated_goal_ids": linkedByHand ? ["child"] : []],
                ]]],
                goals: goals, activities: ["scales": ["id": "scales", "group_id": "courses"]])
            let notes: [JSONValue] = [
                ["id": "after", "context_type": "activity_instance", "activity_instance_id": "i", "created_at": "2026-12-29T13:00:00Z"],
                ["id": "at", "context_type": "activity_instance", "activity_instance_id": "i", "created_at": "2026-12-29T12:00:00Z"],
                ["id": "before", "context_type": "activity_instance", "activity_instance_id": "i", "created_at": "2026-12-18T12:00:00Z"],
            ]
            var scope = GoalNoteScope(goalId: goalId)
            scope.includeDescendants = descendants
            return scope.filter(notes, sources: sources, groups: [["id": "courses"]]).compactMap { $0["id"]?.string }
        }
        func goals(parent: JSONValue = [], child: JSONValue = [], key: String = "associated_activity_ids", inherits: Bool = false) -> [String: JSONValue] {
            ["parent": ["id": "parent", "attributes": ["created_at": "2026-11-29T12:00:00Z", key: parent]],
             "child": ["id": "child", "attributes": ["created_at": "2026-12-29T12:00:00Z", "parent_id": "parent", key: child,
                                                     "inherit_parent_activities": .bool(inherits)]]]
        }
        #expect(ids(goals: goals(child: ["scales"]), of: "child") == ["after", "at"])
        #expect(ids(goals: goals(child: ["courses"], key: "associated_activity_group_ids"), of: "child") == ["after", "at"])
        #expect(ids(goals: goals(child: ["scales"]), of: "parent", descendants: true) == ["after", "at"])
        #expect(ids(goals: goals(parent: ["scales"]), of: "parent") == ["after", "at", "before"])
        #expect(ids(goals: goals(parent: ["scales"], inherits: true), of: "child") == ["after", "at"])
        #expect(ids(goals: goals(child: ["scales"]), of: "child", linkedByHand: true) == ["after", "at", "before"])
    }
}
