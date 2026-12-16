import FractalAPI
import Foundation
import Testing
@testable import FractalFeatures

@Suite("The Sessions query, as useSessionsPageFilters asks and session_filters.py answers")
struct SessionQueryTests {
    static let utc = TimeZone(identifier: "UTC")!
    static let now = ISO8601DateFormatter().date(from: "2026-11-26T12:00:00Z")!

    static func session(_ id: String, _ start: String, minutes: Double = 30, activities: [String] = [],
                        links: [String] = []) -> JSONValue {
        let startDate = ISO8601DateFormatter().date(from: start)!
        return ["id": .string(id), "session_start": .string(start),
                "session_end": .string(ISO8601DateFormatter().string(from: startDate.addingTimeInterval(minutes * 60))),
                "activity_instances": .array(activities.map { ["activity_definition_id": .string($0),
                                                               "associated_goal_ids": .array(links.map(JSONValue.string))] })]
    }

    @Test func presetsCountBackFromTodayAsTheHookDoes() {
        var query = SessionQuery()
        #expect(query.range(today: "2026-11-26") == ("2026-08-29", "2026-11-26"))
        query.choose(.week)
        #expect(query.range(today: "2026-11-26") == ("2026-11-20", "2026-11-26"))
        query.choose(.half)
        // setUTCMonth runs a day past the month's end on into the next.
        #expect(query.range(today: "2026-08-31") == ("2026-03-03", "2026-08-31"))
        query.choose(.all)
        #expect(query.range(today: "2026-11-26") == (nil, nil))
        query.setCustom(end: "2026-11-01")
        #expect(query.range(today: "2026-11-26") == ("2026-11-01", "2026-11-01"))
        #expect(query.describe(today: "2026-11-26") == "Nov 1, 2026 – Nov 1, 2026")
        query.day = "2026-11-01"
        query.choose(.week)
        #expect(query.day == nil)
        #expect(SessionQuery().hasActiveFilters == false)
        #expect(query.hasActiveFilters)
    }

    @Test func durationAndActivitiesNarrowTheList() {
        let sessions = [Self.session("short", "2026-11-25T10:00:00Z", minutes: 20, activities: ["scales"]),
                        Self.session("long", "2026-11-24T10:00:00Z", minutes: 50, activities: ["comping"])]
        let context = SessionQuery.Context(timeZone: Self.utc, now: Self.now)
        var query = SessionQuery()
        query.durationMinutes = "30"
        #expect(query.apply(sessions, context: context).compactMap { $0["id"]?.string } == ["long"])
        query.durationOperator = "lt"
        #expect(query.apply(sessions, context: context).compactMap { $0["id"]?.string } == ["short"])
        query = SessionQuery()
        query.activityIds = ["comping"]
        #expect(query.apply(sessions, context: context).compactMap { $0["id"]?.string } == ["long"])
        query = SessionQuery()
        query.sortOrder = "asc"
        #expect(query.apply(sessions, context: context).compactMap { $0["id"]?.string } == ["long", "short"])
    }

    /// A goal matches its own activities, its groups' (subgroups too), its descendants', and instances
    /// linked to it or anything under it.
    @Test func goalsMatchThroughTheirActivities() {
        let goals: [String: JSONValue] = [
            "g": ["id": "g", "attributes": ["parent_id": "r", "associated_activity_group_ids": ["technique"]]],
            "c": ["id": "c", "attributes": ["parent_id": "g", "associated_activity_ids": ["voicings"]]],
            "other": ["id": "other", "attributes": ["parent_id": "r"]],
        ]
        let activities: [String: JSONValue] = ["scales": ["id": "scales", "group_id": "picking"],
                                               "voicings": ["id": "voicings"], "comping": ["id": "comping"],
                                               "ear": ["id": "ear"]]
        let groups: [JSONValue] = [["id": "technique"], ["id": "picking", "parent_id": "technique"]]
        let sessions = [Self.session("group", "2026-11-25T10:00:00Z", activities: ["scales"]),
                        Self.session("child", "2026-11-24T10:00:00Z", activities: ["voicings"]),
                        Self.session("linked", "2026-11-23T10:00:00Z", activities: ["ear"], links: ["c"]),
                        Self.session("none", "2026-11-22T10:00:00Z", activities: ["comping"])]
        let context = SessionQuery.Context(goals: goals, activities: activities, groups: groups, timeZone: Self.utc, now: Self.now)
        var query = SessionQuery()
        query.goalIds = ["g"]
        #expect(query.apply(sessions, context: context).compactMap { $0["id"]?.string } == ["group", "child", "linked"])
        query.goalIds = ["other"]
        #expect(query.apply(sessions, context: context).isEmpty)
    }

    @Test func theHeatmapCountsEveryDayOfTheRangeAndIgnoresTheChosenDay() {
        let sessions = [Self.session("a", "2026-11-25T10:00:00Z", minutes: 40), Self.session("b", "2026-11-25T18:00:00Z", minutes: 20),
                        Self.session("c", "2026-11-20T10:00:00Z", minutes: 30)]
        let context = SessionQuery.Context(timeZone: Self.utc, now: Self.now)
        var query = SessionQuery()
        query.choose(.week)
        query.day = "2026-11-20"
        let map = query.heatmap(sessions, context: context)
        #expect(map.days.count == 7)
        #expect(map.days.first?.date == "2026-11-26")
        #expect(map.totalSessions == 3)
        #expect(map.level(map.days[1]) == 4)
        #expect(map.subtitle == "3 sessions from 2026-11-20 to 2026-11-26")
        #expect(query.apply(sessions, context: context).compactMap { $0["id"]?.string } == ["c"])
        query.heatmapByDuration = true
        #expect(query.heatmap(sessions, context: context).subtitle == "90 min total from 2026-11-20 to 2026-11-26")
    }
}
