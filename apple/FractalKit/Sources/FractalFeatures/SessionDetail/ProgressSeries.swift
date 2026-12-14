import FractalAPI
import Foundation

/// The Progress pane's chart over GET /activities/{id}/progress-series (ProgressChartView.jsx): a
/// scatter of two metrics (ScatterPlot.jsx), or a trend of one metric or yield per session
/// (MetricTrendsChart), each session's sets reduced as `set_aggregation` says.
public struct ProgressSeries: Sendable {
    public struct Point: Identifiable, Sendable, Hashable {
        public let instanceId: String
        public let date: Date?
        public let x: Double
        public let y: Double
        public let current: Bool
        public var id: String { instanceId }
    }

    public struct GoalLine: Identifiable, Sendable, Equatable {
        public let id: String
        public let label: String
        public let unit: String
        public let threshold: Double?
        public let op: String?
        public let points: [Point]
    }

    public enum Kind: Sendable, Equatable { case goal, scatter, trend, none }

    public let kind: Kind
    public let title: String
    public let seriesName: String
    public let xLabel: String
    public let yLabel: String
    public let points: [Point]
    public let goalLines: [GoalLine]

    public static let yieldId = "__yield__"

    public init(_ series: JSONValue) {
        let settings = series["chart_settings"] ?? [:]
        let definition = series["activity_definition"] ?? [:]
        let metrics = definition["metric_definitions"]?.array ?? []
        let metric = { (id: String?) in metrics.first { $0["id"]?.string == id } }
        let shortName = { (id: String?) -> String in
            if id == Self.yieldId { return "Yield" }
            return metric(id)?["name"]?.string ?? "Metric"
        }
        let label = { (id: String?) -> String in
            if id == Self.yieldId { return "Yield" }
            guard let found = metric(id) else { return "" }
            let unit = found["unit"]?.string ?? ""
            return unit.isEmpty ? found["name"]?.string ?? "" : "\(found["name"]?.string ?? "") (\(unit))"
        }
        let handling = settings["set_aggregation"]?.string ?? "top"
        let current = series["current_instance_id"]?.string
        let instances = series["instances"]?.array ?? []
        let date = { (instance: JSONValue) in
            (instance["session_date"]?.string ?? instance["time_start"]?.string ?? instance["created_at"]?.string)
                .flatMap(SessionCardContent.parseDate)
        }

        switch settings["kind"]?.string {
        case "goal":
            let chart = series["chart"]
            let built = GoalConditionSeries.build(condition: chart?["condition"], instances: instances, activity: definition)
            let goalName = chart?["goal_name"]?.string ?? ""
            kind = .goal
            title = goalName.isEmpty ? "Goal Progress" : "Goal: \(goalName)"
            seriesName = built.series.first?.label ?? ""
            xLabel = "Session"
            yLabel = built.series.first.map { $0.unit.isEmpty ? $0.label : "\($0.label) (\($0.unit))" } ?? ""
            let mapped: [GoalLine] = built.series.map { item in
                let linePoints: [Point] = zip(built.points, item.data).compactMap { pt, value in
                    guard let value else { return nil }
                    return Point(instanceId: pt.instanceId, date: pt.date, x: pt.date.timeIntervalSince1970, y: value, current: pt.instanceId == current)
                }
                return GoalLine(id: item.id, label: item.label, unit: item.unit, threshold: item.threshold, op: item.op, points: linePoints)
            }
            goalLines = mapped
            points = built.points.enumerated().map { idx, pt in
                let y = built.series.first?.data[idx] ?? 0
                return Point(instanceId: pt.instanceId, date: pt.date, x: pt.date.timeIntervalSince1970, y: y, current: pt.instanceId == current)
            }
        case "scatter":
            let xId = settings["x_metric_id"]?.string, yId = settings["y_metric_id"]?.string
            let lower = metric(yId)?["higher_is_better"]?.bool == false
            kind = .scatter
            title = "\(shortName(yId)) vs \(shortName(xId))"
            seriesName = shortName(yId)
            xLabel = label(xId)
            yLabel = label(yId)
            goalLines = []
            points = instances.compactMap { instance in
                guard let xId, let yId, let id = instance["id"]?.string else { return nil }
                let rows = Self.rows(instance).compactMap { values -> (Double, Double)? in
                    guard let x = values[xId], let y = values[yId] else { return nil }
                    return (x, y)
                }
                guard !rows.isEmpty else { return nil }
                let chosen: (Double, Double)
                if handling == "average" {
                    let mean = { (values: [Double]) in (values.reduce(0, +) / Double(values.count) * 100).rounded() / 100 }
                    chosen = (mean(rows.map(\.0)), mean(rows.map(\.1)))
                } else {
                    chosen = rows.dropFirst().reduce(rows[0]) { best, row in (lower ? row.1 < best.1 : row.1 > best.1) ? row : best }
                }
                return Point(instanceId: id, date: date(instance), x: chosen.0, y: chosen.1, current: id == current)
            }
        case "activity_trend", "metric_trend":
            let isActivityTrend = settings["kind"]?.string == "activity_trend"
            let metricId = isActivityTrend
                ? (settings["trend_series"]?.string == "yield" ? Self.yieldId : settings["metric_id"]?.string)
                : settings["y_metric_id"]?.string ?? settings["x_metric_id"]?.string
            kind = .trend
            seriesName = shortName(metricId)
            if isActivityTrend {
                title = "\(shortName(metricId)) over time"
            } else {
                title = "\(shortName(settings["x_metric_id"]?.string)) and \(shortName(settings["y_metric_id"]?.string)) over time"
            }
            xLabel = "Session"
            yLabel = label(metricId)
            goalLines = []
            let tracked = ProgressAggregations.tracked(metrics)
            points = instances.compactMap { instance -> Point? in
                guard let metricId, let id = instance["id"]?.string, let when = date(instance) else { return nil }
                let value: Double?
                if metricId == Self.yieldId {
                    value = ProgressAggregations.compute(sets: instance["sets"]?.array ?? [], definitions: tracked).totalYield
                } else {
                    let values = Self.rows(instance).compactMap { $0[metricId] }
                    let lower = metric(metricId)?["higher_is_better"]?.bool == false
                    value = values.isEmpty ? nil : handling == "average" ? values.reduce(0, +) / Double(values.count)
                        : handling == "total" ? values.reduce(0, +) : (lower ? values.min() : values.max())
                }
                return value.map { Point(instanceId: id, date: when, x: when.timeIntervalSince1970, y: $0, current: id == current) }
            }
            .sorted { $0.x < $1.x }
        default:
            kind = .none
            title = ""
            seriesName = ""
            xLabel = ""
            yLabel = ""
            goalLines = []
            points = []
        }
    }

    /// Each set's (or split's / instance's) metric values; skipped sets left out.
    /// Activities with splits group each set's metrics by `split_id` so each split becomes a row.
    static func rows(_ instance: JSONValue) -> [[String: Double]] {
        let readRows = { (metrics: [JSONValue]) -> [[String: Double]] in
            var order: [String] = []
            var bySplit: [String: [String: Double]] = [:]
            for row in metrics {
                guard let id = row["metric_id"]?.string ?? row["metric_definition_id"]?.string,
                      let value = row["value"]?.number ?? row["value"]?.string.flatMap(Double.init) else { continue }
                let split = row["split_id"]?.string ?? row["split_definition_id"]?.string ?? ""
                if bySplit[split] == nil { order.append(split) }
                bySplit[split, default: [:]][id] = value
            }
            return order.compactMap { bySplit[$0] }.filter { !$0.isEmpty }
        }
        if let sets = instance["sets"]?.array, !sets.isEmpty {
            return sets.filter { $0["status"]?.string != "skipped" }.flatMap { readRows($0["metrics"]?.array ?? []) }
        }
        return readRows(instance["metrics"]?.array ?? instance["metric_values"]?.array ?? [])
    }
}
