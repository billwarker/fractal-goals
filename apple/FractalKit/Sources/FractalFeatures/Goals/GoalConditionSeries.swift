import FractalAPI
import Foundation

/// client/src/utils/goalConditionSeries.js and setAggregation.js: a goal's threshold over time, each
/// contributing session's value (or the running total, or the count of qualifying sessions) against
/// the threshold, for the "Progress toward …" chart.
public enum GoalConditionSeries {
    public struct Series: Sendable, Equatable {
        public let id: String
        public let label: String
        public let unit: String
        public let threshold: Double?
        public let op: String?
        public let data: [Double?]
    }

    public struct Point: Sendable, Equatable {
        public let instanceId: String
        public let date: Date
    }

    static func number(_ value: JSONValue?) -> Double? { value?.number ?? value?.string.flatMap(Double.init) }

    static func date(_ instance: JSONValue) -> Date? {
        (instance["session_date"]?.string ?? instance["time_start"]?.string ?? instance["created_at"]?.string).flatMap(SessionCardContent.parseDate)
    }

    /// evidenceSets: each set's values by metric (or the instance's own metrics as one set); skipped sets out.
    static func sets(_ instance: JSONValue) -> [[String: [Double]]] {
        let sets = (instance["sets"]?.array ?? []).filter { $0["status"]?.string != "skipped" }
        let rows = sets.isEmpty ? [instance["metrics"]?.array ?? instance["metric_values"]?.array ?? []] : sets.map { $0["metrics"]?.array ?? [] }
        return rows.map { metrics in
            var values: [String: [Double]] = [:]
            for metric in metrics {
                guard let id = (metric["metric_definition_id"] ?? metric["metric_id"])?.string, let value = number(metric["value"]) else { continue }
                values[id, default: []].append(value)
            }
            return values
        }
        .filter { !$0.isEmpty }
    }

    static func lowerIsBetter(_ op: String?) -> Bool { op == "<=" || op == "<" }

    static func bestRuleValue(_ instance: JSONValue, metricId: String, op: String?) -> Double? {
        let perSet = sets(instance).compactMap { $0[metricId] }.filter { !$0.isEmpty }
            .map { lowerIsBetter(op) ? $0.max()! : $0.min()! }
        guard !perSet.isEmpty else { return nil }
        return lowerIsBetter(op) ? perSet.min() : perSet.max()
    }

    /// setYields: each set's product of the yield metrics (its best value of each).
    static func setYields(_ instance: JSONValue, yieldIds: [String]) -> [Double] {
        guard yieldIds.count >= 2 else { return [] }
        return sets(instance).compactMap { values in
            var product = 1.0
            for id in yieldIds {
                guard let row = values[id], let best = row.max() else { return nil }
                product *= best
            }
            return product
        }
    }

    static func combine(_ values: [Double], _ mode: String) -> Double? {
        guard !values.isEmpty else { return nil }
        switch mode {
        case "average": return values.reduce(0, +) / Double(values.count)
        case "top": return values.max()
        default: return values.reduce(0, +)
        }
    }

    public static func compare(_ actual: Double, _ op: String?, _ threshold: Double) -> Bool {
        switch op {
        case ">=": actual >= threshold - 1e-6
        case ">": actual > threshold
        case "<=": actual <= threshold + 1e-6
        case "<": actual < threshold
        case "==": abs(actual - threshold) <= 1e-6
        default: false
        }
    }

    /// buildConditionSeries.
    public static func build(condition: JSONValue?, instances: [JSONValue], activity: JSONValue?) -> (points: [Point], series: [Series]) {
        let ordered = instances.compactMap { instance in date(instance).map { (instance, $0) } }.sorted { $0.1 < $1.1 }
        let points = ordered.map { Point(instanceId: $0.0["id"]?.string ?? "", date: $0.1) }
        guard let condition else { return (points, []) }
        let metrics = Dictionary((activity?["metric_definitions"]?.array ?? []).compactMap { m in m["id"]?.string.map { ($0, m) } },
                                 uniquingKeysWith: { a, _ in a })
        let yieldIds = activity?["yield_metric_ids"]?.array?.compactMap(\.string) ?? []
        let rules = condition["rules"]?.array ?? []
        let kind = condition["kind"]?.string, measure = condition["measure"]?.string

        if measure == "sets", !rules.isEmpty, kind != "consistency" {
            return (points, rules.prefix(2).map { rule in
                let id = rule["metric_definition_id"]?.string ?? ""
                return Series(id: id, label: metrics[id]?["name"]?.string ?? rule["metric_name"]?.string ?? "Metric",
                              unit: metrics[id]?["unit"]?.string ?? rule["unit"]?.string ?? "", threshold: number(rule["value"]),
                              op: rule["operator"]?.string,
                              data: ordered.map { bestRuleValue($0.0, metricId: id, op: rule["operator"]?.string) })
            })
        }
        if kind == "consistency" {
            var count = 0.0
            let data: [Double?] = ordered.map { instance, _ in
                let qualifies = rules.isEmpty || sets(instance).contains { values in
                    rules.allSatisfy { rule in
                        guard let row = values[rule["metric_definition_id"]?.string ?? ""], !row.isEmpty,
                              let target = number(rule["value"]) else { return false }
                        return row.allSatisfy { compare($0, rule["operator"]?.string, target) }
                    }
                }
                if qualifies { count += 1 }
                return count
            }
            return (points, [Series(id: "count", label: "Qualifying sessions", unit: "", threshold: number(condition["required_count"]),
                                    op: ">=", data: data)])
        }
        if measure == "set_yield" {
            let average = condition["set_aggregate"]?.string == "average"
            let op = condition["operator"]?.string
            return (points, [Series(id: "yield", label: average ? "Average set yield" : "Top set yield", unit: "",
                                    threshold: number(condition["target_value"]), op: op,
                                    data: ordered.map { instance, _ in
                                        average ? combine(setYields(instance, yieldIds: yieldIds), "average")
                                            : setYields(instance, yieldIds: yieldIds).isEmpty ? nil
                                            : (lowerIsBetter(op) ? setYields(instance, yieldIds: yieldIds).min() : setYields(instance, yieldIds: yieldIds).max())
                                    })])
        }
        let isYield = measure == "yield"
        let metricId = condition["metric_definition_id"]?.string ?? ""
        let perInstance: [Double?] = ordered.map { instance, _ in
            if isYield { return combine(setYields(instance, yieldIds: yieldIds), "total") }
            let values = sets(instance).flatMap { $0[metricId] ?? [] }
            return values.isEmpty ? nil : values.reduce(0, +)
        }
        var running = 0.0
        let data: [Double?] = kind == "cumulative" ? perInstance.map { running += $0 ?? 0; return running } : perInstance
        return (points, [Series(id: isYield ? "yield" : metricId,
                                label: isYield ? "Total yield" : metrics[metricId]?["name"]?.string ?? condition["metric_name"]?.string ?? "Total",
                                unit: isYield ? "" : metrics[metricId]?["unit"]?.string ?? condition["metric_unit"]?.string ?? "",
                                threshold: number(condition["target_value"]), op: condition["operator"]?.string, data: data)])
    }
}
