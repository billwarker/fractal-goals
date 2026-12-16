import os
import FractalAPI
import FractalDomain
import Foundation

/// What components/sessions/SessionCardExpanded.jsx shows for one session, worked out from the
/// session's record as the server serializes it (services/_serialize_sessions.py).
public struct SessionCardContent: Identifiable, Equatable, Sendable {
    public struct ProgramInfo: Equatable, Sendable {
        public let programId: String?
        public let programName: String
        public let programColor: String?
        public let blockName: String
        public let blockColor: String?
        public let dayName: String
    }

    public struct Section: Equatable, Sendable {
        public let name: String
        public let duration: String
        public let items: [WorkItem]
    }

    public enum WorkItem: Equatable, Sendable {
        case activity(JSONValue)
        case circuit(JSONValue)
    }

    public enum Body: Equatable, Sendable {
        case quick([JSONValue])
        case sections([Section], notes: String?)
        case empty(String)
    }

    public let id: String
    public let session: JSONValue
    public let name: String
    public let templateName: String?
    public let templateColor: String
    public let description: String?
    public let completed: Bool
    public let paused: Bool
    public let isQuick: Bool
    public let program: ProgramInfo?
    public let start: String?
    public let end: String?
    public let updatedAt: String?
    public let duration: String
    public let completedGoals: [JSONValue]
    public let body: Body

    public var inProgress: Bool { !completed && !paused }
    public var status: String { paused ? "Paused session" : completed ? "Completed session" : "In-progress session" }
    public var notesCount: Int { session["notes"]?.array?.count ?? 0 }

    public init(session: JSONValue) {
        let data = session["attributes"]?["session_data"] ?? [:]
        id = session["id"]?.string ?? ""
        self.session = session
        name = session["name"]?.string ?? ""
        templateName = data["template_name"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        templateColor = Self.templateColor(session)
        description = session["attributes"]?["description"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        completed = session["completed"]?.bool ?? session["attributes"]?["completed"]?.bool ?? false
        paused = session["is_paused"]?.bool ?? session["attributes"]?["is_paused"]?.bool ?? false
        isQuick = Self.isQuick(session)
        program = session["program_info"].flatMap { info in
            guard info.object != nil else { return nil }
            return ProgramInfo(programId: info["program_id"]?.string, programName: info["program_name"]?.string ?? "",
                               programColor: info["program_color"]?.string, blockName: info["block_name"]?.string ?? "",
                               blockColor: info["block_color"]?.string, dayName: info["day_name"]?.string ?? "")
        }
        start = data["session_start"]?.string ?? session["session_start"]?.string ?? session["attributes"]?["session_start"]?.string
        end = data["session_end"]?.string ?? session["session_end"]?.string ?? session["attributes"]?["session_end"]?.string
        updatedAt = session["attributes"]?["updated_at"]?.string
        duration = isQuick && end == nil ? "-" : Self.hourMinute(Self.durationSeconds(session))
        completedGoals = Self.sortedCompletedGoals(session["completed_goals"]?.array ?? [])

        let instances = session["activity_instances"]?.array ?? []
        if isQuick {
            let quick = Self.quickActivities(data: data, instances: instances)
            body = quick.isEmpty ? .empty("No activities recorded for this quick session") : .quick(quick)
        } else if let sections = data["sections"]?.array, !sections.isEmpty {
            body = .sections(sections.map { Self.section($0, instances: instances) },
                             notes: data["notes"]?.string.flatMap { $0.isEmpty ? nil : $0 })
        } else {
            body = .empty("No session data available")
        }
    }

    // MARK: Rules, from utils/sessionRuntime.js and hooks/useSessionDuration.js

    /// getTemplateData: the template's data, else the session's.
    static func templateData(_ entity: JSONValue) -> JSONValue {
        for candidate in [entity["template_data"], entity["attributes"]?["session_data"], entity["session_data"]] {
            if let candidate, candidate.object != nil { return candidate }
        }
        return [:]
    }

    /// isQuickSession: the runtime type, "quick" in any case, else normal.
    static func isQuick(_ session: JSONValue) -> Bool {
        let data = templateData(session)
        let type = data["session_type"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? session["session_type"]?.string
        return type?.trimmingCharacters(in: .whitespaces).lowercased() == "quick"
    }

    /// getTemplateColor: a valid "#rrggbb" from the template data, else the default blue.
    public static func templateColor(_ session: JSONValue) -> String {
        let candidates: [String?] = [
            templateData(session)["template_color"]?.string,
            session["session_template_color"]?.string,
            session["template_color"]?.string,
            session["attributes"]?["template_color"]?.string,
            session["template"]?["template_color"]?.string,
            session["template"]?["color"]?.string,
        ]
        for candidate in candidates {
            if let trimmed = candidate?.trimmingCharacters(in: .whitespaces),
               trimmed.wholeMatch(of: /#[0-9A-Fa-f]{6}/) != nil {
                return trimmed
            }
        }
        return SessionTime.defaultTemplateColor
    }

    /// calculateSessionDuration: the saved active time, else end minus start less pauses, else the
    /// activities' own times.
    static func durationSeconds(_ session: JSONValue) -> Double? {
        let data = session["attributes"]?["session_data"]
        if let total = session["attributes"]?["total_duration_seconds"]?.number ?? session["total_duration_seconds"]?.number,
           total > 0 {
            return total
        }
        let start = data?["session_start"]?.string ?? session["session_start"]?.string ?? session["attributes"]?["session_start"]?.string
        let end = data?["session_end"]?.string ?? session["session_end"]?.string ?? session["attributes"]?["session_end"]?.string
        if let start = start.flatMap(parseDate), let end = end.flatMap(parseDate) {
            let seconds = (end.timeIntervalSince(start)).rounded(.down)
            if seconds > 0 { return max(0, seconds - pausedSeconds(session, at: end)) }
        }
        var total = 0.0
        for section in data?["sections"]?.array ?? [] {
            for exercise in section["exercises"]?.array ?? [] where exercise["instance_id"]?.string != nil {
                total += exercise["duration_seconds"]?.number ?? 0
            }
        }
        return total > 0 ? total : nil
    }

    static func pausedSeconds(_ session: JSONValue, at now: Date) -> Double {
        let paused = session["is_paused"]?.bool ?? session["attributes"]?["is_paused"]?.bool ?? false
        let total = session["total_paused_seconds"]?.number ?? session["attributes"]?["total_paused_seconds"]?.number ?? 0
        var current = 0.0
        if paused, let since = (session["last_paused_at"]?.string ?? session["attributes"]?["last_paused_at"]?.string).flatMap(parseDate) {
            current = max(0, now.timeIntervalSince(since).rounded(.down))
        }
        return max(0, total + current)
    }

    /// formatHourMinuteDuration: "0:35", "1:05"; "-" for none.
    public static func hourMinute(_ seconds: Double?) -> String {
        guard let seconds, seconds > 0, !seconds.isNaN else { return "-" }
        let whole = Int(seconds.rounded(.down))
        return "\(whole / 3600):" + String(format: "%02d", (whole % 3600) / 60)
    }

    /// formatShortDuration: "11:00" as minutes and seconds; "--:--" for none.
    public static func short(_ seconds: Double?) -> String {
        guard let seconds, seconds > 0 else { return "--:--" }
        let whole = Int(seconds.rounded(.down))
        return String(format: "%02d:%02d", whole / 60, whole % 60)
    }

    static let levelOrder = ["UltimateGoal": 0, "LongTermGoal": 1, "MidTermGoal": 2, "ShortTermGoal": 3, "ImmediateGoal": 4]

    /// The goals completed in the session, each once, by level and then name.
    static func sortedCompletedGoals(_ goals: [JSONValue]) -> [JSONValue] {
        var seen = Set<String>()
        var collected: [JSONValue] = []
        func visit(_ goal: JSONValue) {
            let id = goal["id"]?.string ?? goal["attributes"]?["id"]?.string
            if let id {
                guard !seen.contains(id) else { return }
                seen.insert(id)
            }
            collected.append(goal)
            for child in goal["children"]?.array ?? [] { visit(child) }
        }
        goals.forEach(visit)
        let rank = { (goal: JSONValue) -> Int in
            if let explicit = goal["level_rank"]?.number ?? goal["attributes"]?["level_rank"]?.number { return Int(explicit) }
            return levelOrder[goal["type"]?.string ?? goal["attributes"]?["type"]?.string ?? ""] ?? Int.max
        }
        let name = { (goal: JSONValue) in goal["name"]?.string ?? goal["attributes"]?["name"]?.string ?? "" }
        return collected.enumerated().sorted { left, right in
            let (a, b) = (rank(left.element), rank(right.element))
            if a != b { return a < b }
            let order = name(left.element).localizedCompare(name(right.element))
            return order == .orderedSame ? left.offset < right.offset : order == .orderedAscending
        }.map(\.element)
    }

    static func asActivity(_ instance: JSONValue) -> JSONValue {
        guard var fields = instance.object else { return instance }
        fields["type"] = "activity"
        fields["activity_id"] = instance["activity_definition_id"] ?? .null
        fields["instance_id"] = instance["id"] ?? .null
        fields["name"] = .string(instance["name"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? "Activity")
        return .object(fields)
    }

    /// A quick session's activities in the order the session lists them, else as recorded.
    static func quickActivities(data: JSONValue, instances: [JSONValue]) -> [JSONValue] {
        let ordered = (data["activity_ids"]?.array ?? []).compactMap(\.string)
        guard !ordered.isEmpty else { return instances.map(asActivity) }
        let byId = Dictionary(instances.compactMap { instance in instance["id"]?.string.map { ($0, instance) } },
                              uniquingKeysWith: { first, _ in first })
        return ordered.compactMap { byId[$0] }.map(asActivity)
    }

    /// SessionSectionGrid's SectionColumn: the typed items, else the listed instances; the time is the
    /// work's own, else the plan's.
    static func section(_ section: JSONValue, instances: [JSONValue]) -> Section {
        let items: [WorkItem]
        if let typed = section["items"]?.array {
            items = typed.compactMap { item in
                switch item["type"]?.string {
                case "circuit": item["circuit"].flatMap { $0.isNull ? nil : .circuit($0) }
                case "activity": item["activity"].flatMap { $0.isNull ? nil : .activity($0) }
                default: nil
                }
            }
        } else {
            let ids = (section["activity_ids"]?.array ?? []).compactMap(\.string)
            items = ids.compactMap { id in
                instances.first { $0["id"]?.string == id }.map { instance in
                    var activity = asActivity(instance)
                    if case .object(var fields) = activity {
                        fields["name"] = .string(instance["name"]?.string ?? "")
                        activity = .object(fields)
                    }
                    return .activity(activity)
                }
            }
        }
        let seconds = items.reduce(0.0) { sum, item in
            switch item {
            case .activity(let work), .circuit(let work): sum + (work["duration_seconds"]?.number ?? 0)
            }
        }
        let minutes = section["duration_minutes"]?.number.map(ProgressAggregations.format) ?? "0"
        return Section(name: section["name"]?.string ?? "",
                       duration: seconds > 0 ? short(seconds) : "\(minutes) min (planned)", items: items)
    }

    public static func parseDate(_ text: String) -> Date? {
        // Lists and heatmaps parse the same few thousand timestamps on every rebuild: each is parsed once.
        if let known = parsed.withLock({ $0[text] }) { return known }
        let date = parsers.lazy.compactMap { $0.date(from: text) }.first
        parsed.withLock { cache in
            if cache.count > 50_000 { cache.removeAll(keepingCapacity: true) }
            cache[text] = date
        }
        return date
    }

    /// With fractional seconds, without, and naive (the server's naive timestamps are UTC). Made once:
    /// a parser is costly to make, and ISO8601DateFormatter is safe to share across threads.
    private nonisolated(unsafe) static let parsers: [ISO8601DateFormatter] = ([
        [.withInternetDateTime, .withFractionalSeconds],
        [.withInternetDateTime],
        [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate],
    ] as [ISO8601DateFormatter.Options]).map { options in
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = options
        return formatter
    }
    private static let parsed = OSAllocatedUnfairLock<[String: Date?]>(initialState: [:])

    /// formatSessionCardDate: "Nov 25, 2026, 01:30 PM" in the user's timezone; a bare date as "Nov 25, 2026".
    public static func cardDate(_ text: String?, timeZone: TimeZone) -> String {
        guard let text, !text.isEmpty else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if text.count == 10, text.contains("-"), !text.contains("T") {
            formatter.dateFormat = "yyyy-MM-dd"
            formatter.timeZone = .current
            guard let date = formatter.date(from: text) else { return text }
            formatter.dateFormat = "MMM d, yyyy"
            return formatter.string(from: date)
        }
        guard let date = parseDate(text) else { return text }
        formatter.timeZone = timeZone
        formatter.dateFormat = "MMM d, yyyy, hh:mm a"
        return formatter.string(from: date)
    }
}

/// What ActivityCard.jsx shows for one activity instance, beyond its raw record.
public struct ActivityCardContent: Equatable, Sendable {
    public struct SetRow: Equatable, Sendable {
        public struct Metric: Equatable, Sendable {
            public let metricId: String
            public let name: String
            public let value: String
            public let hint: String?
            public let improved: Bool?
        }

        public struct Split: Equatable, Sendable {
            public let name: String
            public let metrics: [Metric]
        }

        public let index: Int
        public let metrics: [Metric]
        public let splits: [Split]
        public let yield: String?
        public let yieldDelta: String?
        public let yieldImproved: Bool?
        public let tags: [JSONValue]
    }

    public struct Summary: Equatable, Sendable {
        public let label: String
        public let value: String
        public let delta: String?
        public let improved: Bool?

        public init(label: String, value: String, delta: String? = nil, improved: Bool? = nil) {
            self.label = label
            self.value = value
            self.delta = delta
            self.improved = improved
        }
    }

    public let name: String
    public let completed: Bool
    public let paused: Bool
    public let inProgress: Bool
    public let status: String
    public let group: String?
    public let average: String?
    public let duration: String?
    public let tags: [JSONValue]
    public let sets: [SetRow]
    public let summary: [Summary]
    public let timelineSummary: [Summary]
    public let singleMetrics: [SetRow.Metric]
    public let description: String?
    public let notes: String?

    /// - Parameters:
    ///   - definition: the activity's definition, for metric and split names.
    ///   - groups: the fractal's activity groups, for the "Group - Subgroup" line.
    ///   - stats: the session's `stats`, for the average time.
    ///   - rootDeltaMode: the fractal's `progress_settings.delta_display_mode`.
    public init(activity: JSONValue, definition: JSONValue?, groups: [JSONValue], stats: JSONValue?, rootDeltaMode: String?) {
        let mode = Self.deltaMode(definition: definition, root: rootDeltaMode)
        let hasSplits = (definition?["has_splits"]?.bool ?? false) && !(definition?["split_definitions"]?.array ?? []).isEmpty
        let comparison = activity["progress_comparison"].present
        name = activity["name"]?.string ?? ""
        completed = activity["completed"]?.bool ?? activity["attributes"]?["completed"]?.bool
            ?? ProgressAggregations.truthy(activity["time_stop"])
        paused = activity["is_paused"]?.bool ?? activity["attributes"]?["is_paused"]?.bool ?? false
        inProgress = !completed && !paused && ProgressAggregations.truthy(activity["time_start"])
        status = paused ? "Paused activity" : completed ? "Completed activity"
            : inProgress ? "In-progress activity" : "Incomplete activity"

        let groupId = definition?["group_id"]?.string ?? activity["group_id"]?.string
        let breadcrumb = groupId.map { Self.breadcrumb($0, groups: groups) }.flatMap { $0.isEmpty ? nil : $0 }
        group = breadcrumb ?? activity["group_name"]?.string
        let definitionId = definition?["id"]?.string ?? activity["activity_definition_id"]?.string ?? activity["activity_id"]?.string
        average = definitionId.flatMap { Self.average(stats?["activity_durations"]?[$0]) }
        duration = activity["instance_id"]?.string != nil
            ? activity["duration_seconds"]?.number.map(SessionCardContent.short) : nil
        tags = activity["tags"]?.array ?? []
        description = activity["description"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        notes = activity["notes"]?.string.flatMap { $0.isEmpty ? nil : $0 }

        let metricDefinitions = definition?["metric_definitions"]?.array ?? []
        let tracked = ProgressAggregations.tracked(metricDefinitions)
        let rawSets = activity["sets"]?.array ?? []
        let hasSets = activity["has_sets"]?.bool ?? !rawSets.isEmpty
        let isActivity = activity["type"]?.string == "activity"
        let metricInfo = { (id: String?) in metricDefinitions.first { $0["id"]?.string == id } }
        let splitName = { (id: String?) in
            (definition?["split_definitions"]?.array ?? []).first { $0["id"]?.string == id }?["name"]?.string ?? ""
        }

        var aggregate: ProgressAggregations.Result?
        if hasSets, !rawSets.isEmpty {
            if let server = comparison?["derived_summary"]?["auto_aggregations"], server.object != nil {
                aggregate = .init(server: server)
            } else if !tracked.isEmpty {
                aggregate = ProgressAggregations.compute(sets: rawSets, definitions: tracked)
            }
        }
        let yields = ProgressAggregations.canComputeYield(tracked)
            ? Dictionary((aggregate?.yieldPerSet ?? []).map { ($0.index, $0.yield) }, uniquingKeysWith: { first, _ in first })
            : [:]
        let isFirstInstance = comparison?["is_first_instance"]?.bool == true
        let prevAutoAgg = comparison?["derived_summary"]?["prev_auto_aggregations"]
        let prevYields: [Int: Double] = (!isFirstInstance && ProgressAggregations.canComputeYield(tracked))
            ? Dictionary((prevAutoAgg?["yield_per_set"]?.array ?? []).compactMap { row -> (Int, Double)? in
                guard let idx = row["set_index"]?.number.map(Int.init), let y = row["yield"]?.number else { return nil }
                return (idx, y)
            }, uniquingKeysWith: { first, _ in first })
            : [:]

        let metricIdOf = { (metric: JSONValue) in metric["metric_id"]?.string ?? metric["metric_definition_id"]?.string }
        let splitIdOf = { (metric: JSONValue) in metric["split_id"]?.string ?? metric["split_definition_id"]?.string }
        let shown = { (metrics: [JSONValue]) in
            metrics.filter { metric in
                let named = !(metricInfo(metricIdOf(metric))?["name"]?.string ?? metric["name"]?.string ?? "").isEmpty
                let split = splitIdOf(metric) != nil
                return named && ProgressAggregations.truthy(metric["value"]) && (hasSplits ? split : !split)
            }
        }
        let row = { (metric: JSONValue, setIndex: Int?, label: String?) -> SetRow.Metric in
            let id = metricIdOf(metric) ?? ""
            let info = metricInfo(id)
            let unit = info?["unit"]?.string ?? metric["unit"]?.string ?? ""
            let hint = ProgressHint.text(metricId: id, setIndex: setIndex, comparison: comparison, mode: mode)
            let valueText = unit.isEmpty ? ProgressAggregations.display(metric["value"]) : "\(ProgressAggregations.display(metric["value"])) \(unit)"
            return SetRow.Metric(metricId: id, name: label ?? info?["name"]?.string ?? metric["name"]?.string ?? "",
                                 value: valueText,
                                 hint: hint?.label, improved: hint.map { $0.tone == .neutral ? nil : $0.tone == .improved } ?? nil)
        }

        if isActivity, hasSets, !rawSets.isEmpty {
            let activityTagIds = Set(tags.compactMap { $0["id"]?.string })
            sets = rawSets.enumerated().map { index, set in
                let metrics = shown(set["metrics"]?.array ?? [])
                var splits: [SetRow.Split] = []
                if hasSplits {
                    var order: [String] = []
                    var bySplit: [String: [JSONValue]] = [:]
                    for metric in metrics {
                        let split = splitIdOf(metric) ?? ""
                        if bySplit[split] == nil { order.append(split) }
                        bySplit[split, default: []].append(metric)
                    }
                    splits = order.map { split in
                        SetRow.Split(name: splitName(split), metrics: bySplit[split]!.map { row($0, index, nil) })
                    }
                }
                let setYieldDelta = hasSplits ? nil : Self.yieldDelta(current: yields[index], previous: prevYields[index], mode: mode)
                return SetRow(index: index, metrics: hasSplits ? [] : metrics.map { row($0, index, nil) }, splits: splits,
                              yield: hasSplits ? nil : yields[index].map(ProgressAggregations.format),
                              yieldDelta: setYieldDelta?.label, yieldImproved: setYieldDelta?.improved,
                              tags: (set["tags"]?.array ?? []).filter { !activityTagIds.contains($0["id"]?.string ?? "") })
            }
            summary = aggregate.map { Self.summary($0, tracked: tracked, comparison: comparison, mode: mode) } ?? []
            timelineSummary = aggregate.map { Self.timelineSummary($0, tracked: tracked, comparison: comparison, mode: mode) } ?? []
        } else {
            sets = []
            summary = []
            timelineSummary = []
        }

        if isActivity, !hasSets, let metrics = activity["metrics"]?.array ?? activity["metric_values"]?.array {
            singleMetrics = shown(metrics).map { metric in
                let info = metricInfo(metricIdOf(metric))
                let split = splitName(splitIdOf(metric))
                let metricName = info?["name"]?.string ?? metric["name"]?.string ?? ""
                return row(metric, nil, split.isEmpty ? metricName : "\(split) - \(metricName)")
            }
        } else {
            singleMetrics = []
        }
    }

    /// ActivityProgressSummary: "Yield: 2498 · Best S3: 1020 · Total Tempo: 498 bpm".
    static func summary(_ aggregate: ProgressAggregations.Result, tracked: [JSONValue], comparison: JSONValue?,
                        mode: String) -> [Summary] {
        let hasYield = ProgressAggregations.canComputeYield(tracked) && aggregate.totalYield != nil
        var rows: [Summary] = []
        if hasYield, let total = aggregate.totalYield {
            let previous = comparison?["metric_comparisons"]?.array?.first { $0["type"]?.string == "yield" }?["previous_value"]?.number
            let delta = previous.flatMap { ProgressHint.total(current: total, previous: $0, mode: mode) }
            rows.append(Summary(label: "Yield:", value: ProgressAggregations.format(total), delta: delta?.label,
                                improved: delta?.improved ?? false))
        }
        if let best = aggregate.bestSetIndex {
            let value: String
            if hasYield, let yield = aggregate.bestSetYield {
                value = ProgressAggregations.format(yield)
            } else {
                value = tracked.compactMap { definition -> String? in
                    guard let id = definition["id"]?.string, let found = aggregate.bestSetValues[id] else { return nil }
                    return "\(ProgressAggregations.format(found)) \(definition["unit"]?.string ?? "")"
                }.joined(separator: " × ")
            }
            if !value.isEmpty { rows.append(Summary(label: "Best S\(best + 1):", value: value, delta: nil, improved: false)) }
        }
        for definition in tracked where definition["is_additive"]?.bool != false {
            guard let id = definition["id"]?.string, let total = aggregate.additiveTotals[id] else { continue }
            rows.append(Summary(label: "Total \(definition["name"]?.string ?? ""):",
                                value: "\(ProgressAggregations.format(total)) \(definition["unit"]?.string ?? "")",
                                delta: nil, improved: false))
        }
        return rows
    }

    /// ActivityTimeline.jsx's renderYieldDelta: `(▲36.6%)`, `(▼12%)`, `(0%)`, or `(+50)` / `(-50)` / `(0)`.
    public static func yieldDelta(current: Double?, previous: Double?, mode: String) -> (label: String, improved: Bool?)? {
        guard let current, let previous else { return nil }
        let delta = current - previous
        if abs(delta) < 0.001 { return (mode == "absolute" ? "(0)" : "(0%)", nil) }
        if mode == "absolute" || previous == 0 {
            let formatted = ProgressAggregations.format(abs(delta))
            return delta > 0 ? ("(+\(formatted))", true) : ("(-\(formatted))", false)
        }
        let pct = ProgressAggregations.format(abs((delta / previous) * 100))
        return delta > 0 ? ("(▲\(pct)%)", true) : ("(▼\(pct)%)", false)
    }

    /// ActivityTimeline.jsx's timelineAggSummary: "Total yield: 3450 (▲36.6%)   Best: Set 2 · 925".
    static func timelineSummary(_ aggregate: ProgressAggregations.Result, tracked: [JSONValue], comparison: JSONValue?,
                                mode: String) -> [Summary] {
        let hasYield = ProgressAggregations.canComputeYield(tracked) && aggregate.totalYield != nil
        let isFirst = comparison?["is_first_instance"]?.bool == true
        let prevTotal = isFirst ? nil : comparison?["derived_summary"]?["prev_auto_aggregations"]?["total_yield"]?.number
        var rows: [Summary] = []
        if hasYield, let total = aggregate.totalYield {
            let delta = yieldDelta(current: total, previous: prevTotal, mode: mode)
            rows.append(Summary(label: "Total yield:", value: ProgressAggregations.format(total), delta: delta?.label, improved: delta?.improved))
        }
        if let best = aggregate.bestSetIndex {
            let suffix: String
            if hasYield, let yield = aggregate.bestSetYield {
                suffix = " · \(ProgressAggregations.format(yield))"
            } else {
                suffix = tracked.compactMap { definition -> String? in
                    guard let id = definition["id"]?.string, let found = aggregate.bestSetValues[id] else { return nil }
                    let unit = definition["unit"]?.string ?? ""
                    return unit.isEmpty ? " · \(ProgressAggregations.format(found))" : " · \(ProgressAggregations.format(found)) \(unit)"
                }.joined()
            }
            rows.append(Summary(label: "Best:", value: "Set \(best + 1)\(suffix)", delta: nil, improved: nil))
        }
        return rows
    }

    /// resolveEffectiveDeltaDisplayMode: the activity's choice, else the fractal's, else percent.
    public static func deltaMode(definition: JSONValue?, root: String?) -> String {
        for mode in [definition?["delta_display_mode"]?.string, root] where mode == "percent" || mode == "absolute" {
            return mode!
        }
        return "percent"
    }

    /// getGroupBreadcrumb: "Parent - Child".
    public static func breadcrumb(_ groupId: String, groups: [JSONValue]) -> String {
        var parts: [String] = []
        var current: String? = groupId
        var seen = Set<String>()
        while let id = current, !seen.contains(id) {
            seen.insert(id)
            guard let group = groups.first(where: { $0["id"]?.string == id }) else { break }
            parts.insert(group["name"]?.string ?? "", at: 0)
            current = group["parent_id"]?.string
        }
        return parts.joined(separator: " - ")
    }

    /// getAverageDurationStat: "Avg 12m" once there is more than one sample.
    static func average(_ stats: JSONValue?) -> String? {
        guard let stats, (stats["sample_count"]?.number ?? stats["session_count"]?.number ?? 0) > 1,
              let seconds = stats["average_duration_seconds"]?.number, seconds > 0 else { return nil }
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = Int((Double(total % 3600) / 60).rounded())
        if hours > 0, minutes > 0 { return "\(hours)h \(minutes)m" }
        if hours > 0 { return "\(hours)h" }
        if minutes > 0 { return "\(minutes)m" }
        return "<1m"
    }
}
