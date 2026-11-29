import FractalAPI
import Foundation
import Testing
@testable import FractalFeatures

@Suite("Analytics charts, as the web computes them")
struct AnalyticsTests {
    struct Grains: Decodable {
        struct Start: Decodable { let day: String; let grain: String; let expected: String }
        struct Count: Decodable { let first: String; let last: String; let grain: String; let expected: Int }
        struct Resolve: Decodable { let requested: String?; let first: String; let last: String; let budget: Int; let expected: String }
        let bucket_start: [Start]
        let bucket_count: [Count]
        let resolve_grain: [Resolve]
    }

    static let grains: Grains = {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../..").standardized
        let data = try! Data(contentsOf: root.appending(path: "tests/fixtures/chart_grain_cases.json"))
        return try! JSONDecoder().decode(Grains.self, from: data)
    }()

    @Test func bucketsMatchTheSharedChartGrainCases() {
        for item in Self.grains.bucket_start {
            #expect(ChartGrain.bucketStart(item.day, item.grain) == item.expected, "\(item.day) \(item.grain)")
        }
        for item in Self.grains.bucket_count {
            #expect(ChartGrain.bucketCount(item.first, item.last, item.grain) == item.expected, "\(item.first)…\(item.last) \(item.grain)")
        }
        for item in Self.grains.resolve_grain {
            #expect(ChartGrain.resolve(item.requested, item.first, item.last, budget: item.budget) == item.expected,
                    "\(item.requested ?? "nil") \(item.first)…\(item.last) \(item.budget)")
        }
    }

    @Test func bucketRowsKeepQuietPeriodsAsGaps() {
        let result = ChartGrain.rows([("2026-03-02", 60), ("2026-03-02", 30), ("2026-03-04", 10)], grain: "day")
        #expect(result.grain == "day")
        #expect(result.rows.map(\.count) == [2, 0, 1])
        #expect(result.rows.first?.seconds == 90)
    }

    let utc = TimeZone(identifier: "UTC")!

    @Test func sessionChartsCountAsTheWebDoes() {
        let sessions: [JSONValue] = [
            ["session_start": "2026-03-01T09:00:00Z", "session_end": "2026-03-01T10:00:00Z", "completed": true, "total_duration_seconds": 3600,
             "sections": [["name": "Warm-up", "activity_ids": ["i1"]]]],
            ["session_start": "2026-03-02T18:30:00Z", "completed": false, "total_duration_seconds": 1200],
            ["session_start": "2026-03-04T09:10:00Z", "completed": true, "total_duration_seconds": 600],
        ]
        let stats = AnalyticsCharts.sessionStats(sessions)
        #expect(stats == .init(total: 3, completed: 2, rate: 67, seconds: 5400, average: 1800))
        #expect(AnalyticsCharts.duration(5400) == "1h 30m" && AnalyticsCharts.duration(1800) == "30m")
        let hours = AnalyticsCharts.hours(sessions, field: "start", timeZone: utc)
        #expect(hours[9] == 2 && hours[18] == 1)
        #expect(AnalyticsCharts.hours(sessions, field: "end", timeZone: utc)[10] == 1)
        let streaks = AnalyticsCharts.streaks(sessions, today: "2026-03-05", timeZone: utc)
        #expect(streaks.current == 1 && streaks.longest == 2 && streaks.activeDays == 3)
        #expect(AnalyticsCharts.streaks(sessions, today: "2026-03-09", timeZone: utc).current == 0)
        #expect(AnalyticsCharts.sectionTime(sessions, instances: ["a": [["id": "i1", "duration_seconds": 900]]])
                == [.init(label: "Warm-up", value: 900, detail: "15m")])
        #expect(AnalyticsCharts.durationHistogram(sessions, count: 3).map(\.value) == [1, 1, 1])
        #expect(AnalyticsCharts.durationHistogram(sessions, count: 3).map(\.label) == ["0m–20m", "20m–40m", "40m–40m+"])
    }

    @Test func goalChartsCountAsTheWebDoes() {
        let goals: [JSONValue] = [
            ["name": "Root", "level_name": "Ultimate", "level_rank": 0, "completed": false, "age_days": 120, "activity_duration_seconds": 7200,
             "last_evidence_at": "2026-03-01T00:00:00Z", "created_at": "2025-11-01T00:00:00Z"],
            ["name": "A", "level_name": "Short", "level_rank": 2, "completed": true, "completed_at": "2026-02-10T12:00:00Z", "age_days": 40],
            ["name": "B", "level_name": "Short", "level_rank": 2, "completed": false, "age_days": 5, "activity_duration_seconds": 0,
             "created_at": "2026-03-20T00:00:00Z"],
        ]
        #expect(AnalyticsCharts.completionRate(goals).map(\.label) == ["Ultimate", "Short"])
        #expect(AnalyticsCharts.completionRate(goals).last?.value == 50)
        #expect(AnalyticsCharts.aging(goals).map(\.value) == [1, 0, 0, 1])
        #expect(AnalyticsCharts.momentum(goals).map(\.label) == ["Root"])
        let now = ChartGrain.date("2026-03-25")
        #expect(AnalyticsCharts.stale(goals, now: now).map { $0.goal["name"]?.string } == ["Root"])
        #expect(AnalyticsCharts.stale(goals, now: now).first?.days == 24)
        #expect(AnalyticsCharts.completions(goals, timeZone: utc).map(\.total) == [1])
    }

    @Test func metricProgressSignsEachChange() {
        let rows = AnalyticsCharts.metricProgress([
            ["id": "2", "session_date": "2026-03-02T00:00:00Z", "progress_comparison": ["metric_comparisons": [
                ["metric_id": "m", "pct_change": 10, "improved": true, "metric_name": "Tempo"]]]],
            ["id": "3", "session_date": "2026-03-03T00:00:00Z", "progress_comparison": ["metric_comparisons": [
                ["metric_id": "m", "pct_change": 5, "regressed": true]]]],
            ["id": "1", "session_date": "2026-03-01T00:00:00Z"],
        ], metricId: "m")
        #expect(rows.map(\.value) == [10, -5])
        #expect(rows.first?.metricName == "Tempo")
    }

    @Test func groupMixCountsActivitiesDonePerGroup() {
        let bars = AnalyticsCharts.groupMix(activities: [["id": "a", "group_id": "g"], ["id": "b"]], groups: [["id": "g", "name": "Technique"]],
                                            instances: ["a": [[:], [:]], "b": [[:]]])
        #expect(bars.map(\.label) == ["Technique", "Ungrouped"] && bars.map(\.value) == [2, 1])
    }
}

@Suite("Session templates, as the web's builder saves them")
struct TemplateDraftTests {
    @Test func aStoredTemplateRoundTripsAndNewItemsGetKeys() {
        let stored: JSONValue = ["name": "Daily", "template_data": ["template_color": "#123456", "sections": [
            ["name": "Warm-up", "duration_minutes": 10, "items": [["type": "activity", "activity_definition_id": "a", "name": "Scales", "item_key": "k"]]],
            ["name": "Legacy", "duration_minutes": 5, "activities": [["activity_id": "b", "name": "Old"]]],
        ]]]
        var draft = TemplateDraft(stored)
        #expect(draft.totalMinutes == 15 && draft.color == "#123456")
        #expect(draft.sections[1].items == [["type": "activity", "activity_definition_id": "b", "name": "Old"]])
        draft.add(["id": "c", "name": "Comping"], toSection: 0, key: "new")
        draft.add(["id": "circuit:x", "circuit_definition_id": "x", "name": "Warm-up circuit"], toSection: 0, key: "c1")
        draft.moveSection(1, up: true)
        #expect(draft.sections.map(\.name) == ["Legacy", "Warm-up"])
        #expect(draft.data["sections"]?.array?[1]["items"] == [
            ["type": "activity", "activity_definition_id": "a", "name": "Scales", "item_key": "k"],
            ["type": "activity", "activity_definition_id": "c", "name": "Comping", "item_key": "new"],
            ["type": "circuit", "circuit_definition_id": "x", "item_key": "c1"],
        ])
        #expect(draft.data["total_duration_minutes"] == 15)
        #expect(TemplateDraft(stored, copy: true).name == "Daily (Copy)")
    }

    @Test func validationReadsAsTheWebs() {
        var draft = TemplateDraft()
        #expect(draft.problem == "Template name is required")
        draft.name = "X"
        #expect(draft.problem == "Add at least one section to the template.")
        #expect(throws: ActivityDraft.DraftError(message: "Section name is required")) {
            try TemplateDraft.sectionDuration(name: " ", minutes: "5").get()
        }
        #expect((try? TemplateDraft.sectionDuration(name: "A", minutes: "abc").get()) == 10)
        #expect(throws: ActivityDraft.DraftError(message: "Duration must be at least 1 minute")) {
            try TemplateDraft.sectionDuration(name: "A", minutes: "-2").get()
        }
    }
}

@Suite("Analytics filters, as analyticsGlobalFilters.js resolves them")
struct AnalyticsFilterTests {
    static let cases = SharedModelCaseTests.load("analytics_filter_cases.json")

    @Test func goalActivityAndGroupFiltersKeepWhatTheWebKeeps() {
        let instances = (Self.cases["activity_instances"]?.object ?? [:]).mapValues { $0.array ?? [] }
        for item in Self.cases["resolve"]?.array ?? [] {
            let resolved = AnalyticsFilters(item["filters"]).resolve(goals: Self.cases["goals"]?.array ?? [],
                                                                    activities: Self.cases["activities"]?.array ?? [],
                                                                    groups: Self.cases["activity_groups"]?.array ?? [], instances: instances)
            let name = item["name"]?.string ?? ""
            #expect(resolved.goalIds.sorted() == (item["goal_ids"]?.array ?? []).compactMap(\.string), "\(name) goals")
            #expect(resolved.activityIds?.sorted() == item["activity_ids"]?.array?.compactMap(\.string), "\(name) activities")
            #expect(resolved.sessionIds.sorted() == (item["session_ids"]?.array ?? []).compactMap(\.string), "\(name) sessions")
        }
    }

    @Test func sessionAndTagScopesKeepWhatTheWebKeeps() {
        let sessions = Self.cases["sessions"]?.array ?? []
        let filters = Dictionary((Self.cases["resolve"]?.array ?? []).map { ($0["name"]?.string ?? "", $0["filters"]) }, uniquingKeysWith: { a, _ in a })
        for item in Self.cases["session_scope"]?.array ?? [] {
            let scope = AnalyticsFilters(filters[item["name"]?.string ?? ""] ?? nil)
            #expect(sessions.filter(scope.keeps(session:)).compactMap { $0["id"]?.string } == (item["kept"]?.array ?? []).compactMap(\.string))
        }
        let instances = (Self.cases["activity_instances"]?.object ?? [:]).sorted { $0.key < $1.key }.flatMap { $0.value.array ?? [] }
        for item in Self.cases["instance_scope"]?.array ?? [] {
            let scope = AnalyticsFilters(item["filters"])
            #expect(instances.filter { scope.keeps(instance: $0, session: [:]) }.compactMap { $0["id"]?.string }
                    == (item["kept"]?.array ?? []).compactMap(\.string), "\(item["filters"] ?? .null)")
        }
    }

    @Test func filtersSaveWithTheViewAndCountWhatsActive() {
        var filters = AnalyticsFilters()
        #expect(!filters.isActive && filters.activeCount == 0)
        filters.goalIds = ["g"]
        filters.tagIds = []
        filters.start = "2026-11-01"
        #expect(filters.activeCount == 3)
        #expect(AnalyticsFilters(filters.json).goalIds == ["g"] && AnalyticsFilters(filters.json).tagIds == [])
    }
}
