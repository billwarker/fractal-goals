import FractalAPI
import Foundation
import Observation

/// A goal's Timeline tab (GoalActivityHeatmap.jsx, GoalTimelineFeed.jsx): the calendar of completed
/// activities and events from GET /goals/{id}/activity-heatmap, and its entries twenty at a time. Both
/// are server reads, kept by this phone so the tab still reads offline.
@MainActor
@Observable
public final class GoalTimelineModel {
    public let rootId: String
    public let goalId: String
    public var includeChildren = true {
        didSet { if includeChildren != oldValue { selectedDate = nil; Task { await load() } } }
    }
    public var selectedDate: String? {
        didSet { if selectedDate != oldValue { Task { await loadEntries() } } }
    }
    public private(set) var calendar: JSONValue?
    public private(set) var entries: [JSONValue] = []
    public private(set) var total: Int?
    public private(set) var hasMore = false
    public private(set) var loadingEntries = false
    public private(set) var stale = false
    private var cursor: String?
    let app: AppModel

    public init(app: AppModel, rootId: String, goalId: String) {
        self.app = app
        self.rootId = rootId
        self.goalId = goalId
    }

    var timeZone: String {
        app.timeZone.identifier
    }

    var path: String { "\(rootId)/goals/\(goalId)/activity-heatmap" }

    public func load() async {
        let read = CachedRead(app: app, path: path, query: ["include_children": includeChildren ? "true" : "false", "timezone": timeZone])
        await read.load()
        calendar = read.value
        stale = read.stale
        await loadEntries()
    }

    /// The first page of entries (for the chosen day, if one is), then more with `loadMore`.
    public func loadEntries() async {
        var query = ["view": "entries", "metric": "events", "limit": "20", "timezone": timeZone,
                     "include_children": includeChildren ? "true" : "false"]
        if let selectedDate {
            query["date"] = selectedDate
            if let end = calendar?["range_end"]?.string { query["calendar_date"] = end }
        }
        loadingEntries = true
        defer { loadingEntries = false }
        let read = CachedRead(app: app, path: path, query: query)
        await read.load()
        entries = read.value?["entries"]?.array ?? []
        total = read.value?["pagination"]?["total"]?.number.map(Int.init)
        hasMore = read.value?["pagination"]?["has_more"]?.bool ?? false
        cursor = read.value?["pagination"]?["next_cursor"]?.string
    }

    public func loadMore() async {
        guard hasMore, let cursor, let api = app.account?.api else { return }
        var query = ["view": "entries", "metric": "events", "limit": "20", "timezone": timeZone, "cursor": cursor,
                     "include_children": includeChildren ? "true" : "false"]
        if let selectedDate { query["date"] = selectedDate }
        guard let page = try? await api.get(path, query: query, as: JSONValue.self) else { return }
        entries += page["entries"]?.array ?? []
        hasMore = page["pagination"]?["has_more"]?.bool ?? false
        self.cursor = page["pagination"]?["next_cursor"]?.string
    }

    public var days: [JSONValue] { calendar?["days"]?.array ?? [] }

    /// heatmapIntensity for activities: 0, then 1, 2–3, 4–6, 7+.
    nonisolated public static func level(activities: Double) -> Int {
        guard activities > 0 else { return 0 }
        return [2.0, 4.0, 7.0].firstIndex { activities < $0 }.map { $0 + 1 } ?? 4
    }

    /// dayLabel: "2026-11-25 · 1 completed activity · 2 events · Goal paused".
    nonisolated public static func dayLabel(_ day: JSONValue) -> String {
        let activities = Int(day["activities"]?.number ?? 0), events = Int(day["events"]?.number ?? 0)
        let milestones = Int(day["milestones"]?.number ?? 0)
        var label = "\(day["date"]?.string ?? "") · \(activities) completed activit\(activities == 1 ? "y" : "ies") · \(events) event\(events == 1 ? "" : "s")"
        if milestones > 0 { label += " · \(milestones) milestone\(milestones == 1 ? "" : "s")" }
        if day["paused"]?.bool == true { label += " · Goal paused" }
        return label
    }

    public var summary: String {
        "\(Int(calendar?["work_days"]?.number ?? 0)) days with recorded work · \(Int(calendar?["total_activities"]?.number ?? 0)) completed activities"
            + Self.timeSpent(calendar?["total_duration_seconds"]?.number ?? 0)
    }

    /// GoalActivityHeatmap.jsx's timeSpent: " · 3h 20m on activities" (chartFormat's formatDuration), left out under a minute.
    nonisolated public static func timeSpent(_ seconds: Double) -> String {
        guard seconds >= 60 else { return "" }
        let whole = Int(seconds.rounded())
        let (hours, minutes) = (whole / 3600, (whole % 3600) / 60)
        let text = hours > 0 ? (minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h") : "\(minutes)m"
        return " · \(text) on activities"
    }
}

/// goalTimelineViewModel.js `normalizeTimelineEntry`: how one event reads.
public struct GoalTimelineEntry: Sendable {
    public let eventLabel: String
    public let title: String
    /// A goal event's "Completed Mid Term goal:" and name, around its icon.
    public let goalTitle: (action: String, level: String, name: String)?
    public let timestamp: String?
    public let contextText: String?
    public let duration: String?
    public let metrics: [String]
    /// An activity completion's instance, shown as its card.
    public let activityInstance: JSONValue?
    public let activityDefinition: JSONValue?
    public let progressRecord: JSONValue?
    public let goalType: String?
    public let levelBadge: String?
    public let completedGoal: Bool

    static let lifecycle = ["goal.created", "goal.completed", "goal.uncompleted", "goal.paused", "goal.resumed"]

    public init(_ item: JSONValue) {
        let payload = item["payload"] ?? [:]
        let type = item["event_type"]?.string ?? ""
        let isLifecycle = Self.lifecycle.contains(type)
        let activityName = payload["activity_name"]?.string ?? payload["name"]?.string ?? payload["definition_name"]?.string
        let strip = { (pattern: String) in (item["title"]?.string ?? "").replacing(try! Regex(pattern).ignoresCase(), with: "") }
        let targetName = payload["name"]?.string ?? strip("^(Created|Achieved) target:\\s*")
        let goalName = payload["goal_name"]?.string ?? strip("^(Created|Completed|Uncompleted|Paused|Resumed) goal:\\s*")
        let nonEmpty = { (text: String?) -> String? in text.flatMap { $0.isEmpty ? nil : $0 } }
        title = switch type {
        case "activity.completed": "Completed activity: \(activityName ?? "Activity")"
        case "activity.associated": "Associated activity: \(activityName ?? "Activity")"
        case "activity.disassociated": "Disassociated activity: \(activityName ?? "Activity")"
        case "activity_group.associated": "Associated activity group: \(payload["activity_group_name"]?.string ?? "Activity group")"
        case "activity_group.disassociated": "Disassociated activity group: \(payload["activity_group_name"]?.string ?? "Activity group")"
        case "target.created": "Created target: \(nonEmpty(targetName) ?? "Target")"
        case "target.achieved": "Achieved target: \(nonEmpty(targetName) ?? "Target")"
        case "goal.created": "Created goal: \(nonEmpty(goalName) ?? "Goal")"
        case "goal.completed": "Completed goal: \(nonEmpty(goalName) ?? "Goal")"
        case "goal.uncompleted": "Uncompleted goal: \(nonEmpty(goalName) ?? "Goal")"
        case "goal.paused": "Paused goal: \(nonEmpty(goalName) ?? "Goal")"
        case "goal.resumed": "Resumed goal: \(nonEmpty(goalName) ?? "Goal")"
        default: item["title"]?.string ?? "Timeline event"
        }
        let label = switch type {
        case "activity.completed": "Completed activity"
        case "activity.associated": "Activity association"
        case "activity.disassociated": "Activity disassociation"
        case "activity_group.associated": "Activity group association"
        case "activity_group.disassociated": "Activity group disassociation"
        case "target.created": "Target created"
        case "target.achieved": "Target achieved"
        case "goal.created": "Goal created"
        case "goal.completed": "Goal completed"
        case "goal.uncompleted": "Goal uncompleted"
        case "goal.paused": "Goal paused"
        case "goal.resumed": "Goal resumed"
        default: "Timeline event"
        }
        eventLabel = nonEmpty(item["subtitle"]?.string) ?? (isLifecycle ? "" : label)
        let level = payload["level"]
        let levelName = payload["level_name"]?.string ?? level?["name"]?.string ?? payload["type"]?.string
        let isGoalEntry = item["type"]?.string == "child_goal" || item["type"]?.string == "goal_lifecycle"
        if isLifecycle {
            let action = switch type {
            case "goal.completed": "Completed"
            case "goal.uncompleted": "Uncompleted"
            case "goal.paused": "Paused"
            case "goal.resumed": "Resumed"
            default: "Created"
            }
            let shortLevel = (isGoalEntry ? levelName : nil).map { $0.replacing(/\s+goal$/.ignoresCase(), with: "").trimmingCharacters(in: .whitespaces) } ?? ""
            goalTitle = (action, shortLevel, payload["goal_name"]?.string ?? "Goal")
        } else {
            goalTitle = nil
        }
        timestamp = item["timestamp"]?.string
        switch item["relationship"]?.string {
        case "descendant":
            contextText = isLifecycle ? nil : item["type"]?.string == "child_goal" ? "via child goal"
                : item["source_goal_name"]?.string.map { "via child goal: \($0)" } ?? "via child goal"
        case "parent_inherited":
            contextText = item["source_goal_name"]?.string.map { "inherited from parent: \($0)" } ?? "inherited from parent"
        default:
            contextText = nil
        }
        duration = payload["duration_seconds"]?.number.flatMap { $0 > 0 ? Self.duration($0) : nil }
        metrics = (payload["metrics"]?.array ?? []).compactMap(Self.metricText).prefix(4).map { $0 }
        if type == "activity.completed" {
            var instance = payload.object ?? [:]
            instance["id"] = payload["id"] ?? item["entity_id"] ?? item["id"] ?? .null
            instance["created_at"] = payload["created_at"] ?? item["timestamp"] ?? .null
            if instance["metric_values"]?.array == nil { instance["metric_values"] = payload["metrics"] ?? .array([]) }
            instance["session_name"] = payload["session_name"] ?? item["subtitle"] ?? .null
            instance["session_template_name"] = payload["session_template_name"] ?? payload["session_name"] ?? item["subtitle"] ?? .null
            instance["session_template_color"] = payload["session_template_color"] ?? payload["template_color"] ?? .null
            activityInstance = .object(instance)
        } else {
            activityInstance = nil
        }
        activityDefinition = payload["activity_definition"].nonNull
        progressRecord = payload["progress_comparison"].nonNull
        goalType = isGoalEntry ? payload["type"]?.string : nil
        levelBadge = isGoalEntry && !isLifecycle ? levelName : nil
        completedGoal = type == "goal.completed"
    }

    /// formatDurationSeconds: "1h 5m", "12m".
    static func duration(_ seconds: Double) -> String {
        let whole = Int(seconds)
        let (hours, minutes) = (whole / 3600, (whole % 3600) / 60)
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }

    /// formatMetricDisplayValue: "Tempo: 162 bpm".
    static func metricText(_ metric: JSONValue) -> String? {
        guard let raw = metric["value"], !raw.isNull else { return nil }
        let value: String
        if let number = raw.number ?? raw.string.flatMap(Double.init) {
            value = number.rounded() == number ? String(Int(number)) : ProgressAggregations.format(number)
        } else {
            value = ProgressAggregations.display(raw)
        }
        let unit = metric["unit"]?.string ?? ""
        return "\(metric["name"]?.string ?? "Metric"): \(value)\(unit.isEmpty ? "" : " \(unit)")"
    }
}
