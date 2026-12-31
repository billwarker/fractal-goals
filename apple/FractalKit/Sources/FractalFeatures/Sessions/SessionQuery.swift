import FractalAPI
import FractalDomain
import Foundation

/// The Sessions page's query (hooks/useSessionsPageFilters.js), applied to the phone's copy as the
/// server applies it to the database (services/session_filters.py, `get_session_heatmap`).
public struct SessionQuery: Equatable, Sendable {
    public enum Preset: String, CaseIterable, Sendable {
        case week = "7d", month = "30d", quarter = "90d", half = "6m", year = "1y", all, custom

        public var label: String {
            switch self {
            case .week: "7D"
            case .month: "30D"
            case .quarter: "90D"
            case .half: "6M"
            case .year: "1Y"
            case .all: "All"
            case .custom: "Custom"
            }
        }

        /// describeSessionRange's words for a preset.
        var lookback: String {
            switch self {
            case .week: "last 7 days"
            case .month: "last 30 days"
            case .quarter: "last 90 days"
            case .half: "last 6 months"
            case .year: "last year"
            case .all: "all time"
            case .custom: ""
            }
        }
    }

    public var sortBy = "session_start"
    public var sortOrder = "desc"
    public var preset = Preset.quarter
    /// A custom range's days ("YYYY-MM-DD"); presets work theirs out from today.
    public var customStart = ""
    public var customEnd = ""
    public var heatmapByDuration = false
    public var durationOperator = "gt"
    /// Whole minutes as typed; empty for any.
    public var durationMinutes = ""
    public var activityIds: [String] = []
    public var goalIds: [String] = []
    /// A day chosen on the heatmap: the list narrows to it, the heatmap keeps the range.
    public var day: String?

    public init() {}

    public var hasActiveFilters: Bool { self != SessionQuery(heatmapByDuration: heatmapByDuration) }

    init(heatmapByDuration: Bool) { self.heatmapByDuration = heatmapByDuration }

    /// Choosing a range forgets the chosen day, which may fall outside it (updateFilters).
    public mutating func choose(_ preset: Preset) {
        self.preset = preset
        day = nil
    }

    public mutating func setCustom(start: String? = nil, end: String? = nil) {
        if let start { customStart = start }
        if let end { customEnd = end }
        preset = .custom
        day = nil
    }

    /// The range's first and last days, today being in the user's timezone.
    public func range(today: String) -> (start: String?, end: String?) {
        switch preset {
        case .all: return (nil, nil)
        case .custom:
            let end = customEnd.isEmpty ? today : customEnd
            return (customStart.isEmpty ? end : customStart, end)
        case .week: return (Self.addDays(today, -6), today)
        case .month: return (Self.addDays(today, -29), today)
        case .quarter: return (Self.addDays(today, -89), today)
        case .half: return (Self.addMonths(today, -6), today)
        case .year: return (Self.addMonths(today, -12), today)
        }
    }

    /// The pane's subtitle after the count: the chosen day, else "last 90 days" or the custom range.
    public func describe(today: String) -> String {
        if let day { return NoteCardContent.literalDate(day) }
        guard preset == .custom else { return preset.lookback }
        let (start, end) = range(today: today)
        let words = (start.map(NoteCardContent.literalDate), end.map(NoteCardContent.literalDate))
        switch words {
        case let (start?, end?): return "\(start) – \(end)"
        case let (start?, nil): return "since \(start)"
        case let (nil, end?): return "until \(end)"
        default: return "all time"
        }
    }

    // MARK: Dates, as the hook's UTC arithmetic does them

    static func components(_ day: String) -> (Int, Int, Int)? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 ? (parts[0], parts[1], parts[2]) : nil
    }

    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    static func format(_ date: Date) -> String {
        let parts = utc.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    static func addDays(_ day: String, _ count: Int) -> String {
        guard let (y, m, d) = components(day),
              let date = utc.date(from: DateComponents(year: y, month: m, day: d)),
              let moved = utc.date(byAdding: .day, value: count, to: date) else { return day }
        return format(moved)
    }

    /// setUTCMonth: a day past the new month's end runs on into the next, as JavaScript's does.
    static func addMonths(_ day: String, _ count: Int) -> String {
        guard let (y, m, d) = components(day),
              let first = utc.date(from: DateComponents(year: y, month: m + count, day: 1)),
              let moved = utc.date(byAdding: .day, value: d - 1, to: first) else { return day }
        return format(moved)
    }

    public static func today(in zone: TimeZone, now: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    static func localDay(_ date: Date, in zone: TimeZone) -> String { today(in: zone, now: date) }

    // MARK: Applying it

    /// What the query reads besides the sessions: the fractal's goals, activities and groups.
    public struct Context: Sendable {
        public var goals: [String: JSONValue] = [:]
        public var activities: [String: JSONValue] = [:]
        public var groups: [JSONValue] = []
        public var timeZone = TimeZone.current
        public var now = Date()

        public init(goals: [String: JSONValue] = [:], activities: [String: JSONValue] = [:], groups: [JSONValue] = [],
                    timeZone: TimeZone = .current, now: Date = Date()) {
            self.goals = goals
            self.activities = activities
            self.groups = groups
            self.timeZone = timeZone
            self.now = now
        }
    }

    /// `coalesce(session_start, created_at)`.
    static func effective(_ session: JSONValue) -> Date? {
        (session["session_start"]?.string ?? session["created_at"]?.string).flatMap(SessionCardContent.parseDate)
    }

    /// session_duration_seconds_from_row.
    static func durationSeconds(_ session: JSONValue) -> Double {
        if let start = session["session_start"]?.string.flatMap(SessionCardContent.parseDate),
           let end = session["session_end"]?.string.flatMap(SessionCardContent.parseDate) {
            return max(0, end.timeIntervalSince(start).rounded(.towardZero))
        }
        if let total = session["total_duration_seconds"]?.number { return max(0, total.rounded(.towardZero)) }
        if let minutes = session["duration_minutes"]?.number { return max(0, (minutes * 60).rounded(.towardZero)) }
        return 0
    }

    /// `apply_filters` over the given range (a chosen day, or the whole range for the heatmap).
    func matches(_ session: JSONValue, start: String?, end: String?, context: Context, goalActivities: Set<String>?,
                 goalScope: Set<String>) -> Bool {
        let zone = context.timeZone
        if start != nil || end != nil {
            guard let when = Self.effective(session) else { return false }
            let day = Self.localDay(when, in: zone)
            if let start, day < start { return false }
            if let end, day > end { return false }
        }
        let instances = (session["activity_instances"]?.array ?? []).filter { $0["deleted_at"]?.string == nil }
        if !activityIds.isEmpty {
            let wanted = Set(activityIds)
            guard instances.contains(where: { wanted.contains($0["activity_definition_id"]?.string ?? "") }) else { return false }
        }
        if let goalActivities {
            guard instances.contains(where: { instance in
                goalActivities.contains(instance["activity_definition_id"]?.string ?? "")
                    || (instance["associated_goal_ids"]?.array ?? []).contains { goalScope.contains($0.string ?? "") }
            }) else { return false }
        }
        if let minutes = Int(durationMinutes), minutes >= 0 {
            let seconds = Self.durationSeconds(session)
            let target = Double(minutes * 60)
            if durationOperator == "gt" ? !(seconds > target) : !(seconds < target) { return false }
        }
        return true
    }

    /// The sessions the list shows, in its order (`build_ordering`).
    public func apply(_ sessions: [JSONValue], context: Context) -> [JSONValue] {
        let today = Self.today(in: context.timeZone, now: context.now)
        let (start, end) = day.map { ($0, $0) } ?? range(today: today)
        let (goalActivities, scope) = goalFilter(context)
        let kept = sessions.filter { matches($0, start: start, end: end, context: context, goalActivities: goalActivities, goalScope: scope) }
        let descending = sortOrder == "desc"
        let key = { (session: JSONValue) -> (Date, Date, String) in
            let primary = self.sortBy == "updated_at"
                ? (session["updated_at"]?.string ?? session["attributes"]?["updated_at"]?.string).flatMap(SessionCardContent.parseDate)
                : Self.effective(session)
            return (primary ?? .distantPast, session["created_at"]?.string.flatMap(SessionCardContent.parseDate) ?? .distantPast,
                    session["id"]?.string ?? "")
        }
        return kept.sorted { left, right in
            let (a, b) = (key(left), key(right))
            return descending ? a > b : a < b
        }
    }

    /// The activities the goal filter matches (`get_activity_definition_ids_for_goal_filter`), and the goals
    /// whose direct links count: the chosen goals and everything under them. Nil when no goal is chosen.
    func goalFilter(_ context: Context) -> (Set<String>?, Set<String>) {
        guard !goalIds.isEmpty else { return (nil, []) }
        let links = GoalActivityLinks(goals: context.goals, activities: context.activities, groups: context.groups)
        var activities = Set<String>()
        var scope = Set<String>()
        for goal in goalIds {
            activities.formUnion(links.effectiveActivities(of: goal))
            scope.formUnion(links.subtree(goal))
        }
        return (activities, scope)
    }

    // MARK: The heatmap

    public struct Heatmap: Equatable, Sendable {
        public struct Day: Equatable, Sendable {
            public let date: String
            public let count: Int
            public let value: Double
        }

        public let rangeStart: String
        public let rangeEnd: String
        public let byDuration: Bool
        /// Newest first, every day of the range.
        public let days: [Day]
        public var totalSessions: Int { days.reduce(0) { $0 + $1.count } }
        public var totalValue: Double { days.reduce(0) { $0 + $1.value } }
        public var maxValue: Double { days.map(\.value).max() ?? 0 }

        /// The cell's shade, 0 to 4.
        public func level(_ day: Day) -> Int {
            let maximum = maxValue
            return day.value > 0 && maximum > 0 ? min(4, Int((day.value / maximum * 4).rounded(.up))) : 0
        }

        public var subtitle: String {
            byDuration ? "\(Int(totalValue.rounded())) min total from \(rangeStart) to \(rangeEnd)"
                : "\(totalSessions) sessions from \(rangeStart) to \(rangeEnd)"
        }

        public func label(_ day: Day) -> String {
            let sessions = "\(day.count) session\(day.count == 1 ? "" : "s")"
            return "\(day.date): " + (byDuration ? "\(Int(day.value.rounded())) min across \(sessions)" : sessions)
        }
    }

    /// `get_session_heatmap`: sessions (or their minutes) per day across the range, the chosen day aside.
    public func heatmap(_ sessions: [JSONValue], context: Context) -> Heatmap {
        let today = Self.today(in: context.timeZone, now: context.now)
        let (start, end) = range(today: today)
        let (goalActivities, scope) = goalFilter(context)
        var counts: [String: Int] = [:]
        var values: [String: Double] = [:]
        for session in sessions where matches(session, start: start, end: end, context: context, goalActivities: goalActivities,
                                              goalScope: scope) {
            guard let when = Self.effective(session) else { continue }
            let day = Self.localDay(when, in: context.timeZone)
            counts[day, default: 0] += 1
            values[day, default: 0] += heatmapByDuration ? Self.durationSeconds(session) / 60 : 1
        }
        var first = start ?? counts.keys.min() ?? today
        let last = end ?? counts.keys.max() ?? today
        if first > last { first = last }
        var days: [Heatmap.Day] = []
        var current = last
        while current >= first {
            days.append(.init(date: current, count: counts[current] ?? 0, value: values[current] ?? 0))
            current = Self.addDays(current, -1)
        }
        return Heatmap(rangeStart: first, rangeEnd: last, byDuration: heatmapByDuration, days: days)
    }
}

/// services/effective_goal_activities.py over the phone's copy: a goal's activities are its own and its
/// linked groups' (live subgroups included), those of every goal under it, and its parent's when it inherits
/// them. Checked against tests/fixtures/effective_goal_activities_cases.json with the server and the web
/// (client/src/utils/effectiveGoalActivities.js).
struct GoalActivityLinks {
    let goals: [String: JSONValue]
    let activities: [String: JSONValue]
    let groups: [JSONValue]

    static func field(_ goal: JSONValue, _ key: String) -> JSONValue? { goal["attributes"]?[key] ?? goal[key] }

    func children(_ id: String) -> [String] {
        goals.values.filter { (Self.field($0, "parent_id")?.string) == id && $0["deleted_at"]?.string == nil }
            .compactMap { $0["id"]?.string }
    }

    func subtree(_ id: String) -> Set<String> {
        var seen: Set<String> = [id]
        var queue = [id]
        while let next = queue.popLast() {
            for child in children(next) where !seen.contains(child) {
                seen.insert(child)
                queue.append(child)
            }
        }
        return seen
    }

    private var liveGroups: [JSONValue] { groups.filter { $0["deleted_at"]?.string == nil } }
    private var liveActivityIds: Set<String> {
        Set(activities.compactMap { id, activity in activity["deleted_at"]?.string == nil ? id : nil })
    }

    /// `_process_goal`: the goal's own activities and its groups' (with their live subgroups).
    func direct(_ id: String) -> Set<String> {
        guard let goal = goals[id] else { return [] }
        let live = liveActivityIds
        let liveGroups = self.liveGroups
        let liveGroupIds = Set(liveGroups.compactMap { $0["id"]?.string })
        var result = Set((Self.field(goal, "associated_activity_ids")?.array ?? []).compactMap(\.string)).intersection(live)
        var queue = (Self.field(goal, "associated_activity_group_ids")?.array ?? []).compactMap(\.string).filter(liveGroupIds.contains)
        var seen = Set<String>()
        while !queue.isEmpty {
            let group = queue.removeFirst()
            guard !seen.contains(group) else { continue }
            seen.insert(group)
            queue += liveGroups.filter { $0["parent_id"]?.string == group }.compactMap { $0["id"]?.string }
            result.formUnion(activities.filter { live.contains($0.key) && $0.value["group_id"]?.string == group }.map(\.key))
        }
        return result
    }

    /// resolve_effective_goals_by_activity: the goals linking the activity (or a group above it), every
    /// ancestor of those, and their children that inherit from their parent.
    func effectiveGoals(ofActivity activityId: String) -> Set<String> {
        var result = Set<String>()
        for (goalId, goal) in goals where goal["deleted_at"]?.string == nil && direct(goalId).contains(activityId) {
            var cursor: String? = goalId
            while let current = cursor, let node = goals[current], node["deleted_at"]?.string == nil, result.insert(current).inserted {
                cursor = Self.field(node, "parent_id")?.string
            }
            for child in children(goalId) where goals[child].flatMap({ Self.field($0, "inherit_parent_activities")?.bool }) == true {
                result.insert(child)
            }
        }
        return result
    }

    func effectiveActivities(of id: String) -> Set<String> {
        var result = Set<String>()
        for goal in subtree(id) { result.formUnion(direct(goal)) }
        if let goal = goals[id], Self.field(goal, "inherit_parent_activities")?.bool == true,
           let parent = Self.field(goal, "parent_id")?.string, goals[parent] != nil {
            result.formUnion(direct(parent))
        }
        return result
    }

    /// The goals' effective activities, and when each one's notes start counting: when the goal linking it was
    /// created (the inheriting goal for a parent's activities), the earliest where several do
    /// (services/goal_note_read_model.py `load_goal_activity_starts`).
    func activityStarts(of ids: some Sequence<String>) -> [String: Date] {
        var starts: [String: Date] = [:]
        func add(_ activities: Set<String>, from goalId: String) {
            let created = goals[goalId].flatMap { Self.field($0, "created_at")?.string }
                .flatMap(SessionCardContent.parseDate) ?? .distantPast
            for id in activities { starts[id] = min(starts[id] ?? created, created) }
        }
        for goalId in ids.reduce(into: Set<String>(), { $0.formUnion(subtree($1)) }) { add(direct(goalId), from: goalId) }
        for id in ids {
            guard let goal = goals[id], Self.field(goal, "inherit_parent_activities")?.bool == true,
                  let parent = Self.field(goal, "parent_id")?.string, goals[parent] != nil else { continue }
            add(direct(parent), from: id)
        }
        return starts
    }
}
