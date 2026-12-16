import FractalAPI
import Foundation

/// utils/goalConditionLines.js: existing goals on an analytics chart, each marked at its threshold. A goal's
/// per-session rules sit on the axis of their metric; cumulative totals have no matching axis. One icon can
/// only stand for a goal when one point says everything about it: a single rule, or two rules across a
/// scatter plot's x and y. Checked against the web over tests/fixtures/goal_marker_cases.json.
public enum GoalMarkers {
    public struct Rule: Equatable, Sendable {
        /// The chart axis the rule sits on: "x", "y", or a value axis's id ("y0", "y1").
        public let scaleID: String
        public let value: Double
        public let symbol: String
        public let metricId: String
    }

    public struct Marker: Sendable {
        /// The goal's id.
        public let key: String
        /// The goal as `GET goals/conditions` lists it (goal_id, goal_name, completed, condition).
        public let goal: JSONValue
        public let rules: [Rule]
    }

    /// One marker per goal that a single point on this chart can show. `scaleByMetricId` maps a metric id
    /// (or "yield") to the axis showing it; `setsHandling` is what the chart's Yield line plots.
    public static func markers(_ goals: [JSONValue], scaleByMetricId: [String: String], setsHandling: String = "top") -> [Marker] {
        goals.compactMap { goal in
            guard let condition = goal["condition"].present, condition["kind"]?.string != "cumulative" else { return nil }
            let measure = condition["measure"]?.string
            let isYield = measure == "yield" || measure == "set_yield"
            if isYield && !matchesYieldLine(condition, setsHandling: setsHandling) { return nil }
            let conditionRules: [JSONValue] = isYield
                ? [["metric_definition_id": "yield", "operator": condition["operator"] ?? .null, "value": condition["target_value"] ?? .null]]
                : condition["rules"]?.array ?? []
            let rules = conditionRules.compactMap { rule -> Rule? in
                guard let metricId = rule["metric_definition_id"]?.string, let scaleID = scaleByMetricId[metricId],
                      let value = number(rule["value"]) else { return nil }
                let op = rule["operator"]?.string ?? ""
                return Rule(scaleID: scaleID, value: value, symbol: GoalCondition.symbols[op] ?? op, metricId: metricId)
            }
            guard !rules.isEmpty, rules.count == conditionRules.count, onOnePoint(rules), let key = goal["goal_id"]?.string else { return nil }
            return Marker(key: key, goal: goal, rules: rules)
        }
    }

    /// The goals to mark on one goal's progress chart: others on the axes it shares with them, and that goal
    /// itself, first, at its threshold, whatever it measures, since the whole chart is about it. `series` is
    /// the chart's lines (metric id, threshold, operator), the n-th on axis "y<n>".
    public static func chartMarkers(_ goals: [JSONValue], goalId: String?, scaleByMetricId: [String: String],
                                    setsHandling: String = "top",
                                    series: [(id: String, threshold: Double?, op: String?)] = []) -> [Marker] {
        let marked = markers(goals, scaleByMetricId: scaleByMetricId, setsHandling: setsHandling)
        if let own = marked.first(where: { $0.key == goalId }) { return [own] + marked.filter { $0.key != own.key } }
        guard let goal = goals.first(where: { $0["goal_id"]?.string == goalId }), let goalId,
              let index = series.firstIndex(where: { $0.threshold != nil }), let threshold = series[index].threshold else { return marked }
        let op = series[index].op ?? ""
        let rule = Rule(scaleID: "y\(index)", value: threshold, symbol: GoalCondition.symbols[op] ?? op, metricId: series[index].id)
        return [Marker(key: goalId, goal: goal, rules: [rule])] + marked
    }

    /// goalConditionSeries.js's conditionLine(…).setsHandling: what a single-session goal's chart plots on its
    /// Yield line (a session's total, its top set, or its average set); nil for any other goal.
    public static func setsHandling(for condition: JSONValue?) -> String? {
        guard let condition, condition["kind"]?.string == "single_session" else { return nil }
        switch condition["measure"]?.string {
        case "yield": return "total"
        case "set_yield": return condition["set_aggregate"]?.string == "average" ? "average" : "top"
        case "metric": return condition["metric_definition_id"]?.string == nil ? nil : "top"
        case "sets": return condition["rules"]?.array?.count == 1 ? "top" : nil
        default: return nil
        }
    }

    /// Whether a goal's marker stands at this value on this axis, so it needs no line of its own.
    public static func isMarked(_ markers: [Marker], scaleID: String, value: Double) -> Bool {
        markers.contains { $0.rules.contains { $0.scaleID == scaleID && $0.value == value } }
    }

    /// Whether these rules land on one point: one rule, or one each on the x and y axes.
    private static func onOnePoint(_ rules: [Rule]) -> Bool {
        if rules.count == 1 { return true }
        return rules.map(\.scaleID).sorted() == ["x", "y"]
    }

    /// A yield goal sits on the Yield line's axis only when the line plots what it measures.
    private static func matchesYieldLine(_ condition: JSONValue, setsHandling: String) -> Bool {
        if setsHandling == "total" { return condition["measure"]?.string == "yield" }
        let averages = condition["set_aggregate"]?.string == "average"
        return condition["measure"]?.string == "set_yield" && (setsHandling == "average" ? averages : !averages)
    }

    /// `Number(value)` as the web reads it: a number, or a numeric string.
    private static func number(_ value: JSONValue?) -> Double? {
        if let number = value?.number, number.isFinite { return number }
        if let text = value?.string, let number = Double(text.trimmingCharacters(in: .whitespaces)), number.isFinite { return number }
        return nil
    }
}
