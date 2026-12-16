import FractalAPI
import FractalDomain
import Foundation
import Observation

/// pages/Analytics.jsx at phone width: one chart window. Choose Goals, Sessions or Activities, then one
/// of that category's charts (visualizations/registry.js); save it as a named view, or open a saved one.
/// Charts read the same server summaries the web reads, kept on this phone for offline.
@MainActor
@Observable
public final class AnalyticsModel {
    public let rootId: String
    public var category: String?
    public var visualization: String?
    public var activityId: String?
    /// The chart's settings (visualizationStateByKey for the open chart).
    public var state: [String: JSONValue] = [:]
    public private(set) var viewId: String?
    public var viewName = AnalyticsModel.emptyViewName
    /// The filters every chart reads (AnalyticsFiltersSidebar), saved with the view.
    public var filters = AnalyticsFilters() { didSet { if filters != oldValue { rescope() } } }
    public private(set) var savedSignature = ""
    public private(set) var activities: [JSONValue] = [] { didSet { rescope() } }
    public private(set) var groups: [JSONValue] = [] { didSet { rescope() } }
    public private(set) var views: [JSONValue] = []
    public private(set) var templates: [JSONValue] = []
    public private(set) var programs: [JSONValue] = []
    public private(set) var evidence = Evidence(sessions: [], instances: [:]) { didSet { rescope() } }
    /// The evidence the filters leave, kept up to date as they and the data change.
    public private(set) var scopedEvidence = Evidence(sessions: [], instances: [:])
    /// The query console, behind the `analytics_sql_explorer` flag as on the web (Analytics.jsx `showSqlExplorer`):
    /// off unless the server says on.
    public private(set) var showsQueryConsole = false
    public private(set) var evidenceLoading = false
    public private(set) var evidenceStale = false
    public let goals: CachedRead
    public let rollup: CachedRead
    public let tagCatalog: CachedRead
    private let initialViewId: String?
    private var openedInitialView = false
    let app: AppModel

    public static let emptyViewName = "Empty Analytics View"

    public struct Visualization: Sendable, Equatable {
        public let id: String
        public let name: String
        public let needsActivity: Bool
    }

    public static let categories: [(id: String, name: String)] = [("goals", "Goals"), ("sessions", "Sessions"), ("activities", "Activities")]

    public static let registry: [String: [Visualization]] = [
        "goals": [
            .init(id: "stats", name: "Summary Stats", needsActivity: false),
            .init(id: "completionTimeline", name: "Completion Timeline", needsActivity: false),
            .init(id: "timeDistribution", name: "Time Spent Per Goal", needsActivity: false),
            .init(id: "completionRateByLevel", name: "Completion Rate", needsActivity: false),
            .init(id: "goalAging", name: "Goal Aging", needsActivity: false),
            .init(id: "goalMomentum", name: "Goal Momentum", needsActivity: false),
            .init(id: "staleGoals", name: "Stale Goals", needsActivity: false),
        ],
        "sessions": [
            .init(id: "stats", name: "Summary Stats", needsActivity: false),
            .init(id: "sessionTrends", name: "Session Trends", needsActivity: false),
            .init(id: "sectionPie", name: "Section Time", needsActivity: false),
            .init(id: "streaks", name: "Streak Timeline", needsActivity: false),
            .init(id: "startDistribution", name: "Start and End Times", needsActivity: false),
            .init(id: "durationHistogram", name: "Duration Histogram", needsActivity: false),
        ],
        "activities": [
            .init(id: "scatterPlot", name: "Metric Scatter Plot", needsActivity: true),
            .init(id: "activityTrends", name: "Activity Trends", needsActivity: false),
            .init(id: "metricTrends", name: "Metric Trends", needsActivity: true),
            .init(id: "metricProgress", name: "Metric Progress", needsActivity: true),
            .init(id: "groupMix", name: "Group Mix", needsActivity: false),
        ],
    ]

    public init(app: AppModel, rootId: String, initialViewId: String? = nil) {
        self.app = app
        self.rootId = rootId
        self.initialViewId = initialViewId
        goals = CachedRead(app: app, path: "\(rootId)/goals/analytics")
        rollup = CachedRead(app: app, path: "\(rootId)/goals/analytics", query: ["rollup": "true", "duration_mode": "activity"])
        tagCatalog = CachedRead(app: app, path: "\(rootId)/activity-tags")
        savedSignature = signature
    }

    public var timeZone: TimeZone { app.timeZone }

    public func observe() async {
        async let reads: Void = refresh()
        async let activities: Void = observe("activity") { self.activities = $0.sorted { ($0["name"]?.string ?? "") < ($1["name"]?.string ?? "") } }
        async let groups: Void = observe("activity_group") { self.groups = $0 }
        async let views: Void = observe("dashboard") { all in
            self.views = all.filter { $0["kind"]?.string == "view" && $0["deleted_at"]?.string == nil }
                .sorted { ($0["updated_at"]?.string ?? "") > ($1["updated_at"]?.string ?? "") }
            if !self.openedInitialView, let target = self.initialViewId,
               let match = self.views.first(where: { $0["id"]?.string == target }) {
                self.openedInitialView = true
                self.open(view: match)
            }
        }
        async let templates: Void = observe("template") { self.templates = $0.filter { $0["deleted_at"]?.string == nil } }
        async let programs: Void = observe("program") { self.programs = $0 }
        _ = await (reads, activities, groups, views, templates, programs)
    }

    private func observe(_ type: String, _ assign: @escaping @MainActor ([JSONValue]) -> Void) async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe(type, rootId: rootId) { assign(entities.map(\.data)) }
        } catch {}
    }

    public func refresh() async {
        async let goals: Void = goals.load()
        async let rollup: Void = rollup.load()
        async let evidence: Void = loadEvidence()
        async let tags: Void = tagCatalog.load()
        async let flags = try? app.account?.api.get("feature-flags", as: JSONValue.self)
        _ = await (goals, rollup, evidence, tags)
        showsQueryConsole = (await flags)?["flags"]?["analytics_sql_explorer"]?.bool ?? false
        rescope()
    }

    // MARK: Evidence (useSessionEvidenceHistory)

    public struct Evidence: Sendable, Equatable {
        public var sessions: [JSONValue]
        /// Completed activity instances by activity definition.
        public var instances: [String: [JSONValue]]
    }

    /// Every session and activity instance, page by page until the history is complete.
    func loadEvidence() async {
        evidenceLoading = true
        defer { evidenceLoading = false }
        var sessionOffset = 0
        var instanceOffset = 0
        var sessions: [String: JSONValue] = [:]
        var order: [String] = []
        var instances: [String: [JSONValue]] = [:]
        var stale = false
        for _ in 0..<50 {
            let page = CachedRead(app: app, path: "\(rootId)/sessions/analytics-summary",
                                  query: ["limit": "200", "instance_limit": "500", "session_offset": String(sessionOffset),
                                          "instance_offset": String(instanceOffset)])
            await page.load()
            stale = stale || page.stale
            guard let value = page.value else { break }
            for session in value["sessions"]?.array ?? [] {
                guard let id = session["id"]?.string else { continue }
                if sessions[id] == nil { order.append(id) }
                sessions[id] = session
            }
            for (id, rows) in value["activity_instances"]?.object ?? [:] { instances[id, default: []] += rows.array ?? [] }
            if let next = value["evidence_pagination"]?["next_offset"]?.number {
                instanceOffset = Int(next)
            } else if let next = value["session_pagination"]?["next_offset"]?.number {
                sessionOffset = Int(next)
                instanceOffset = 0
            } else {
                break
            }
        }
        evidence = Evidence(sessions: order.compactMap { sessions[$0] }, instances: instances)
        evidenceStale = stale
    }

    public func activityEvidence(_ activityId: String) -> CachedRead {
        CachedRead(app: app, path: "\(rootId)/activities/\(activityId)/analytics-evidence")
    }

    /// GET /{root}/goals/conditions?activity_id=: the goals on an activity, marked on its charts (GoalMarkers).
    public func goalConditions(_ activityId: String) -> CachedRead {
        CachedRead(app: app, path: "\(rootId)/goals/conditions", query: ["activity_id": activityId])
    }

    /// The fractal's goal levels, for the goal markers' icons.
    public var levels: GoalLevels { app.goalLevels(rootId: rootId) }

    public var allGoalRows: [JSONValue] { goals.value?["goals"]?.array ?? [] }

    /// What the filters leave (useVisualizationContext): sessions in the date range and session scope (and,
    /// with a goal or activity filter, those where its activities were done); their instances; the goals.
    public var resolved: AnalyticsFilters.Resolved {
        filters.resolve(goals: allGoalRows, activities: activities, groups: groups, instances: evidence.instances)
    }

    func inRange(_ text: String?) -> Bool {
        guard filters.start != nil || filters.end != nil else { return true }
        guard let day = AnalyticsCharts.day(text, timeZone) else { return false }
        return (filters.start.map { day >= $0 } ?? true) && (filters.end.map { day <= $0 } ?? true)
    }

    func rescope() {
        let resolved = self.resolved
        let sessions = evidence.sessions.filter { session in
            inRange(session["session_start"]?.string ?? session["created_at"]?.string) && filters.keeps(session: session)
                && (resolved.activityIds == nil || resolved.sessionIds.contains(session["id"]?.string ?? ""))
        }
        let byId = Dictionary(evidence.sessions.compactMap { s in s["id"]?.string.map { ($0, s) } }, uniquingKeysWith: { first, _ in first })
        var instances: [String: [JSONValue]] = [:]
        for (activity, rows) in evidence.instances where resolved.activityIds?.contains(activity) ?? true {
            let kept = rows.filter { row in
                inRange(row["session_date"]?.string ?? row["created_at"]?.string)
                    && filters.keeps(instance: row, session: byId[row["session_id"]?.string ?? ""] ?? [:])
            }
            if !kept.isEmpty { instances[activity] = kept }
        }
        scopedEvidence = Evidence(sessions: sessions, instances: instances)
    }

    /// Every program's days, named "Program · Day", for the program-day filter.
    public var programDayChoices: [(id: String, name: String)] {
        programs.flatMap { program in
            (program["days"]?.array ?? []).compactMap { day in
                day["id"]?.string.map { ($0, "\(program["name"]?.string ?? "Program") · \(day["name"]?.string ?? "Day")") }
            }
        }
    }

    public var goalRows: [JSONValue] {
        let scope = resolved.goalIds
        return scope.isEmpty ? allGoalRows : allGoalRows.filter { scope.contains($0["id"]?.string ?? "") }
    }
    public var goalSummary: JSONValue { goals.value?["summary"] ?? [:] }

    // MARK: Choosing

    public var visualizations: [Visualization] { category.flatMap { Self.registry[$0] } ?? [] }
    public var current: Visualization? { visualizations.first { $0.id == visualization } }

    public func choose(category: String?) {
        self.category = category
        visualization = nil
        state = [:]
    }

    public func choose(visualization id: String?) {
        visualization = id
        state = [:]
    }

    /// The view's chart, as SavedViewChart reads it, for the activity charts the phone draws.
    public var savedChart: SavedViewChart { SavedViewChart(layout: layout) }

    // MARK: Saved views (useAnalyticsViews)

    /// A saved view's layout: `{type: 'analytics_view', version, profile}`.
    public var layout: JSONValue {
        var profile: [String: JSONValue] = [
            "selectedCategory": category.map(JSONValue.string) ?? .null,
            "selectedVisualization": visualization.map(JSONValue.string) ?? .null,
            "selectedActivity": activityId.map { ["id": .string($0)] } ?? .null,
        ]
        if let category, let visualization, !state.isEmpty {
            profile["visualizationStateByKey"] = .object(["\(category):\(visualization)": .object(state)])
        }
        return ["type": "analytics_view", "version": 1, "profile": .object(profile), "global_filters": filters.json]
    }

    var signature: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = (try? encoder.encode(layout)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        return "\(viewName)|\(data)"
    }

    public var hasUnsavedChanges: Bool { signature != savedSignature }

    public func open(view: JSONValue) {
        let chart = SavedViewChart(layout: view["layout"])
        let window = SavedViewChart.window(view["layout"])
        category = chart.category
        visualization = window["selectedVisualization"]?.string.map { chart.category == "activities" ? (SavedViewChart.aliases[$0] ?? $0) : $0 }
        activityId = chart.activityId
        state = chart.state
        filters = AnalyticsFilters(view["layout"]?["global_filters"])
        viewId = view["id"]?.string
        viewName = view["name"]?.string ?? Self.emptyViewName
        savedSignature = signature
        if let id = viewId { Task { _ = try? await OnlineAction.send(app, "POST", "roots/\(rootId)/dashboards/\(id)/opened") } }
    }

    public func startNew() {
        category = nil
        visualization = nil
        activityId = nil
        state = [:]
        filters = AnalyticsFilters()
        viewId = nil
        viewName = Self.emptyViewName
        savedSignature = signature
    }

    /// Saves this view: over the open one, or as a new one named `name`.
    public func save(as name: String? = nil) async throws {
        let finalName = (name ?? viewName).trimmingCharacters(in: .whitespaces)
        let body: JSONValue = ["name": .string(finalName), "kind": "view", "layout": layout]
        if let viewId, name == nil {
            _ = try await OnlineAction.send(app, "PUT", "roots/\(rootId)/dashboards/\(viewId)", body: body)
        } else {
            let answer = try await OnlineAction.send(app, "POST", "roots/\(rootId)/dashboards", body: body)
            viewId = answer?["id"]?.string ?? answer?["data"]?["id"]?.string
        }
        viewName = finalName
        savedSignature = signature
    }

    public func delete(view: JSONValue) async throws {
        guard let id = view["id"]?.string else { return }
        _ = try await OnlineAction.send(app, "DELETE", "roots/\(rootId)/dashboards/\(id)")
        if id == viewId { startNew() }
    }

    public func duplicate(view: JSONValue) async throws {
        guard let id = view["id"]?.string else { return }
        _ = try await OnlineAction.send(app, "POST", "roots/\(rootId)/dashboards/\(id)/duplicate")
    }
}

// MARK: Chart maths (ported from the web; see the tests and tests/fixtures/chart_grain_cases.json)

/// utils/chartGrain.js (services/chart_grain.py): calendar buckets for charts. Days are "YYYY-MM-DD".
public enum ChartGrain {
    public static let grains = ["day", "week", "month"]
    public static let autoDayMaxSpan = 45
    public static let autoWeekMaxSpan = 400
    public static let maxChartPoints = 500

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    static func date(_ key: String) -> Date {
        let parts = key.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return Date(timeIntervalSince1970: 0) }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) ?? Date(timeIntervalSince1970: 0)
    }

    static func key(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The first day of the bucket holding `day` (weeks start on Monday).
    public static func bucketStart(_ day: String, _ grain: String) -> String {
        let value = date(day)
        switch grain {
        case "week":
            let weekday = (calendar.component(.weekday, from: value) + 5) % 7
            return key(value.addingTimeInterval(-Double(weekday) * 86_400))
        case "month":
            let parts = calendar.dateComponents([.year, .month], from: value)
            return key(calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: 1)) ?? value)
        default:
            return key(value)
        }
    }

    public static func bucketCount(_ first: String, _ last: String, _ grain: String) -> Int {
        let start = date(bucketStart(first, grain))
        let end = date(bucketStart(last, grain))
        switch grain {
        case "week": return Int((end.timeIntervalSince(start) / (7 * 86_400)).rounded()) + 1
        case "month":
            let a = calendar.dateComponents([.year, .month], from: start)
            let b = calendar.dateComponents([.year, .month], from: end)
            return ((b.year ?? 0) - (a.year ?? 0)) * 12 + (b.month ?? 0) - (a.month ?? 0) + 1
        default: return Int((end.timeIntervalSince(start) / 86_400).rounded()) + 1
        }
    }

    /// The requested grain (or the auto choice for the span), coarsened until it fits the budget.
    public static func resolve(_ requested: String?, _ first: String, _ last: String, budget: Int = maxChartPoints) -> String {
        var grain: String
        if let requested, grains.contains(requested) {
            grain = requested
        } else {
            let span = Int((date(last).timeIntervalSince(date(first)) / 86_400).rounded())
            grain = span <= autoDayMaxSpan ? "day" : span <= autoWeekMaxSpan ? "week" : "month"
        }
        var index = grains.firstIndex(of: grain) ?? 0
        while index < grains.count - 1 && bucketCount(first, last, grains[index]) > budget { index += 1 }
        return grains[index]
    }

    public static func bucketStarts(_ first: String, _ last: String, _ grain: String) -> [String] {
        var starts: [String] = []
        let end = bucketStart(last, grain)
        var cursor = bucketStart(first, grain)
        while cursor <= end && starts.count < 5000 {
            starts.append(cursor)
            let value = date(cursor)
            cursor = grain == "month"
                ? key(calendar.date(byAdding: .month, value: 1, to: value) ?? value)
                : key(value.addingTimeInterval((grain == "week" ? 7 : 1) * 86_400))
        }
        return starts
    }

    public struct Row: Equatable, Sendable {
        public let key: String
        public var count: Int
        public var seconds: Double
    }

    /// bucketRows: items counted per bucket (seconds summed) over every bucket from the first item to the last.
    public static func rows(_ days: [(day: String, seconds: Double)], grain requested: String? = nil) -> (grain: String, rows: [Row]) {
        guard let first = days.map(\.day).min(), let last = days.map(\.day).max() else { return ("day", []) }
        let grain = resolve(requested, first, last)
        var rows = bucketStarts(first, last, grain).map { Row(key: $0, count: 0, seconds: 0) }
        let index = Dictionary(rows.enumerated().map { ($1.key, $0) }, uniquingKeysWith: { first, _ in first })
        for item in days {
            guard let at = index[bucketStart(item.day, grain)] else { continue }
            rows[at].count += 1
            rows[at].seconds += item.seconds
        }
        return (grain, rows)
    }
}

/// The charts' numbers (AnalyticsExtraCharts.jsx, StreakTimeline.jsx, GoalCompletionTimeline.jsx, the
/// summary cards), as pure functions of the server's summaries.
public enum AnalyticsCharts {
    public struct Bar: Equatable, Sendable, Identifiable {
        public let label: String
        public let value: Double
        public var detail: String?
        public var id: String { label }
        public init(label: String, value: Double, detail: String? = nil) {
            self.label = label
            self.value = value
            self.detail = detail
        }
    }

    /// chartFormat.formatDuration: "1h 5m", "45m".
    public static func duration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 { return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h" }
        return "\(minutes)m"
    }

    static func instant(_ text: String?) -> Date? { text.flatMap(SessionCardContent.parseDate) }

    static func day(_ text: String?, _ zone: TimeZone) -> String? {
        guard let date = instant(text) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    // Goals

    /// GoalCompletionRateByLevel: completed of total per level, top level first.
    public static func completionRate(_ goals: [JSONValue]) -> [Bar] {
        var order: [String] = []
        var counts: [String: (total: Int, done: Int)] = [:]
        for goal in goals.sorted(by: { ($0["level_rank"]?.number ?? 99) < ($1["level_rank"]?.number ?? 99) }) {
            let key = goal["level_name"]?.string ?? (goal["type"]?.string ?? "Goal").replacingOccurrences(of: "Goal", with: "")
            if counts[key] == nil { order.append(key) }
            var current = counts[key] ?? (0, 0)
            current.total += 1
            if goal["completed"]?.bool == true { current.done += 1 }
            counts[key] = current
        }
        return order.compactMap { key in
            guard let value = counts[key] else { return nil }
            let rate = (Double(value.done) / Double(value.total) * 100).rounded()
            return Bar(label: key.isEmpty ? "Goal" : key, value: rate, detail: "\(Int(rate))% (\(value.done) of \(value.total))")
        }
    }

    /// GoalAgingChart: active goals by age.
    public static func aging(_ goals: [JSONValue]) -> [Bar] {
        var buckets = [("0–7 days", 0.0), ("8–30 days", 0.0), ("31–90 days", 0.0), ("90+ days", 0.0)]
        for goal in goals where goal["completed"]?.bool != true {
            let age = goal["age_days"]?.number ?? 0
            buckets[age <= 7 ? 0 : age <= 30 ? 1 : age <= 90 ? 2 : 3].1 += 1
        }
        return buckets.map { Bar(label: $0.0, value: $0.1) }
    }

    /// GoalMomentumChart: the twelve goals with the most activity time, in hours.
    public static func momentum(_ goals: [JSONValue]) -> [Bar] {
        goals.map { goal -> (String, Double) in
            let seconds = goal["activity_duration_seconds"]?.number
                ?? (goal["activity_durations_by_date"]?.array ?? []).reduce(0) { $0 + ($1["duration_seconds"]?.number ?? 0) }
            return (goal["name"]?.string ?? "", seconds)
        }
        .filter { $0.1 > 0 }
        .sorted { $0.1 > $1.1 }
        .prefix(12)
        .map { Bar(label: $0.0, value: $0.1 / 3600, detail: duration($0.1)) }
    }

    public struct StaleGoal: Equatable, Sendable {
        public let goal: JSONValue
        public let last: Date?
        public let days: Int
    }

    /// staleGoalRows: active goals with no evidence for 14 days or more, longest first, at most ten.
    public static func stale(_ goals: [JSONValue], now: Date = Date()) -> [StaleGoal] {
        goals.filter { $0["completed"]?.bool != true }.map { goal -> StaleGoal in
            let texts = (goal["activity_durations_by_date"]?.array ?? []).map { $0["date"]?.string }
                + (goal["session_durations_by_date"]?.array ?? []).map { $0["date"]?.string }
                + [goal["last_evidence_at"]?.string, goal["created_at"]?.string]
            let last = texts.compactMap { text in text.flatMap { instant($0) ?? (ChartGrain.date($0) == Date(timeIntervalSince1970: 0) ? nil : ChartGrain.date($0)) } }.max()
            return StaleGoal(goal: goal, last: last, days: last.map { Int(floor(now.timeIntervalSince($0) / 86_400)) } ?? 0)
        }
        .filter { $0.days >= 14 }
        .sorted { $0.days > $1.days }
        .prefix(10).map { $0 }
    }

    /// GoalCompletionTimeline: goals completed so far, by completion day.
    public static func completions(_ goals: [JSONValue], timeZone: TimeZone) -> [(day: String, total: Int)] {
        let days = goals.filter { $0["completed"]?.bool == true }.compactMap { day($0["completed_at"]?.string, timeZone) }.sorted()
        var result: [(String, Int)] = []
        for (index, day) in days.enumerated() {
            if result.last?.0 == day { result[result.count - 1].1 = index + 1 } else { result.append((day, index + 1)) }
        }
        return result
    }

    // Sessions

    public struct SessionStats: Equatable, Sendable {
        public let total: Int
        public let completed: Int
        public let rate: Int
        public let seconds: Double
        public let average: Double
    }

    public static func sessionStats(_ sessions: [JSONValue]) -> SessionStats {
        let completed = sessions.filter { $0["completed"]?.bool == true }.count
        let seconds = sessions.reduce(0) { $0 + ($1["total_duration_seconds"]?.number ?? 0) }
        return SessionStats(total: sessions.count, completed: completed,
                            rate: sessions.isEmpty ? 0 : Int((Double(completed) / Double(sessions.count) * 100).rounded()),
                            seconds: seconds, average: sessions.isEmpty ? 0 : seconds / Double(sessions.count))
    }

    /// getSessionTrendRows: sessions (and their time) per calendar bucket.
    public static func sessionTrends(_ sessions: [JSONValue], grain: String?, timeZone: TimeZone) -> (grain: String, rows: [ChartGrain.Row]) {
        ChartGrain.rows(sessions.compactMap { session in
            day(session["session_start"]?.string ?? session["created_at"]?.string, timeZone).map { ($0, session["total_duration_seconds"]?.number ?? 0) }
        }, grain: grain)
    }

    public struct GroupedRow: Equatable, Sendable, Identifiable {
        public let group: String
        public let key: String
        public let count: Int
        public let seconds: Double
        public var id: String { "\(group)|\(key)" }
    }

    /// groupedBucketRows for Session Trends grouped by template or program day: each group's sessions per
    /// bucket over the same buckets; sessions with neither are "None".
    public static func groupedSessionTrends(_ sessions: [JSONValue], groupBy: String, grain: String?, timeZone: TimeZone,
                                            names: [String: String]) -> (grain: String, rows: [GroupedRow]) {
        let field = groupBy == "template" ? "template_id" : "program_day_id"
        let dated = sessions.compactMap { session -> (day: String, seconds: Double, group: String)? in
            guard let day = day(session["session_start"]?.string ?? session["created_at"]?.string, timeZone) else { return nil }
            let id = session[field]?.string
            let group = id.map { names[$0] ?? session[groupBy == "template" ? "template_name" : "program_day_name"]?.string ?? $0 } ?? "None"
            return (day, session["total_duration_seconds"]?.number ?? 0, group)
        }
        let all = ChartGrain.rows(dated.map { ($0.day, $0.seconds) }, grain: grain)
        var rows: [GroupedRow] = []
        for group in Array(NSOrderedSet(array: dated.map(\.group))) as? [String] ?? [] {
            let mine = ChartGrain.rows(dated.filter { $0.group == group }.map { ($0.day, $0.seconds) }, grain: all.grain)
            let byKey = Dictionary(mine.rows.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
            rows += all.rows.compactMap { bucket in byKey[bucket.key].flatMap { $0.count > 0 ? GroupedRow(group: group, key: bucket.key, count: $0.count, seconds: $0.seconds) : nil } }
        }
        return (all.grain, rows)
    }

    /// SessionSectionPie: tracked activity time per section name.
    public static func sectionTime(_ sessions: [JSONValue], instances: [String: [JSONValue]]) -> [Bar] {
        var durations: [String: Double] = [:]
        for row in instances.values.joined() { if let id = row["id"]?.string { durations[id] = row["duration_seconds"]?.number ?? 0 } }
        var order: [String] = []
        var totals: [String: Double] = [:]
        for session in sessions {
            for section in session["sections"]?.array ?? [] {
                let name = section["name"]?.string ?? "Unnamed section"
                let total = (section["activity_ids"]?.array ?? []).compactMap(\.string).reduce(0) { $0 + (durations[$1] ?? 0) }
                guard total > 0 else { continue }
                if totals[name] == nil { order.append(name) }
                totals[name, default: 0] += total
            }
        }
        return order.map { Bar(label: $0, value: totals[$0] ?? 0, detail: duration(totals[$0] ?? 0)) }
    }

    public struct Streaks: Equatable, Sendable {
        public let current: Int
        public let longest: Int
        public let activeDays: Int
        /// Each run of consecutive days, oldest first.
        public let runs: [(start: String, end: String, length: Int)]

        public static func == (lhs: Streaks, rhs: Streaks) -> Bool {
            lhs.current == rhs.current && lhs.longest == rhs.longest && lhs.activeDays == rhs.activeDays
                && lhs.runs.map(\.start) == rhs.runs.map(\.start) && lhs.runs.map(\.length) == rhs.runs.map(\.length)
        }
    }

    /// StreakTimeline: days with a session; the current streak counts only if the last was today or yesterday.
    public static func streaks(_ sessions: [JSONValue], today: String, timeZone: TimeZone) -> Streaks {
        let days = Set(sessions.compactMap { day($0["session_start"]?.string ?? $0["created_at"]?.string, timeZone) })
        let sorted = days.sorted()
        guard let firstDay = sorted.first else { return Streaks(current: 0, longest: 0, activeDays: 0, runs: []) }
        var runs: [(String, String, Int)] = [(firstDay, firstDay, 1)]
        for (previous, day) in zip(sorted, sorted.dropFirst()) {
            if ChartGrain.bucketCount(previous, day, "day") == 2 {
                runs[runs.count - 1].1 = day
                runs[runs.count - 1].2 += 1
            } else {
                runs.append((day, day, 1))
            }
        }
        let yesterday = ChartGrain.key(ChartGrain.date(today).addingTimeInterval(-86_400))
        let last = sorted.last ?? ""
        let current = last == today || last == yesterday ? runs.last?.2 ?? 0 : 0
        return Streaks(current: current, longest: runs.map(\.2).max() ?? 0, activeDays: sorted.count, runs: runs)
    }

    /// buildSessionTimeDistributionData: sessions by the hour they started (and ended).
    public static func hours(_ sessions: [JSONValue], field: String, timeZone: TimeZone) -> [Int] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var counts = Array(repeating: 0, count: 24)
        for session in sessions {
            let text = field == "end" ? session["session_end"]?.string : session["session_start"]?.string ?? session["created_at"]?.string
            if let date = instant(text) { counts[calendar.component(.hour, from: date)] += 1 }
        }
        return counts
    }

    static func minutesLabel(_ value: Int) -> String {
        if value >= 60 {
            let hours = Double(value) / 60
            return hours.rounded() == hours ? "\(Int(hours))h" : String(format: "%.1fh", hours)
        }
        return "\(value)m"
    }

    /// buildSessionDurationHistogramData: sessions by length, in `count` equal buckets (the last open-ended).
    public static func durationHistogram(_ sessions: [JSONValue], count requested: Int = 5) -> [Bar] {
        let count = max(1, min(30, requested))
        let minutes = sessions.map { max(0, Int((($0["total_duration_seconds"]?.number ?? 0) / 60).rounded())) }
        let size = max(1, Int(ceil(Double(max(minutes.max() ?? 1, 1)) / Double(count))))
        var counts = Array(repeating: 0, count: count)
        for value in minutes { counts[min(value / size, count - 1)] += 1 }
        return (0..<count).map { index in
            let start = index * size
            let label = index == count - 1 ? "\(minutesLabel(start))–\(minutesLabel(start))+" : "\(minutesLabel(start))–\(minutesLabel((index + 1) * size))"
            return Bar(label: label, value: Double(counts[index]))
        }
    }

    // Activities

    /// ActivityGroupMixChart: activities done per group.
    public static func groupMix(activities: [JSONValue], groups: [JSONValue], instances: [String: [JSONValue]]) -> [Bar] {
        let names = Dictionary(groups.compactMap { group in group["id"]?.string.map { ($0, group["name"]?.string ?? "") } }, uniquingKeysWith: { first, _ in first })
        var order: [String] = []
        var totals: [String: Int] = [:]
        for activity in activities {
            let label = activity["group_id"]?.string.flatMap { names[$0] } ?? "Ungrouped"
            let count = instances[activity["id"]?.string ?? ""]?.count ?? 0
            guard count > 0 else { continue }
            if totals[label] == nil { order.append(label) }
            totals[label, default: 0] += count
        }
        return order.map { Bar(label: $0, value: Double(totals[$0] ?? 0), detail: "\(totals[$0] ?? 0) \(totals[$0] == 1 ? "activity" : "activities")") }
    }

    /// getActivityTrendRows: completed activity instances (of one activity, or all) per calendar bucket.
    public static func activityTrends(_ instances: [String: [JSONValue]], activityId: String?, grain: String?,
                                      timeZone: TimeZone) -> (grain: String, rows: [ChartGrain.Row]) {
        let rows = activityId.map { instances[$0] ?? [] } ?? Array(instances.values.joined())
        return ChartGrain.rows(rows.compactMap { row in
            day(row["session_date"]?.string ?? row["time_stop"]?.string ?? row["created_at"]?.string, timeZone)
                .map { ($0, row["duration_seconds"]?.number ?? 0) }
        }, grain: grain)
    }

    public struct ProgressRow: Equatable, Sendable, Identifiable {
        public let id: String
        public let at: Date
        public let value: Double
        public let metricName: String
        public let improved: Bool
        public let regressed: Bool
    }

    /// buildMetricProgressRows: each instance's change from the one before, as a signed percent.
    public static func metricProgress(_ instances: [JSONValue], metricId: String?) -> [ProgressRow] {
        let dated = instances.map { row in
            (row, instant(row["session_date"]?.string ?? row["time_stop"]?.string ?? row["created_at"]?.string) ?? Date(timeIntervalSince1970: 0))
        }
        return dated.sorted { $0.1 < $1.1 }.compactMap { row, at in
            let comparisons = row["progress_comparison"]?["metric_comparisons"]?.array ?? []
            let comparison = metricId.map { id in
                comparisons.first { ($0["metric_id"]?.string ?? $0["metric_definition_id"]?.string) == id }
            } ?? (comparisons.first { $0["pct_change"]?.number != nil || $0["percent_delta"]?.number != nil } ?? comparisons.first)
            guard let comparison, let pct = comparison["pct_change"]?.number ?? comparison["percent_delta"]?.number else { return nil }
            let improved = comparison["improved"]?.bool ?? comparison["is_improvement"]?.bool ?? false
            let regressed = comparison["regressed"]?.bool ?? comparison["is_regression"]?.bool ?? false
            return ProgressRow(id: row["id"]?.string ?? UUID().uuidString, at: at, value: improved ? abs(pct) : regressed ? -abs(pct) : 0,
                               metricName: comparison["metric_name"]?.string ?? "Metric", improved: improved, regressed: regressed)
        }
    }
}
