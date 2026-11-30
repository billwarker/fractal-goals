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

    public enum Kind: Sendable, Equatable { case scatter, trend, none }

    public let kind: Kind
    public let title: String
    public let seriesName: String
    public let xLabel: String
    public let yLabel: String
    public let points: [Point]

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
        case "scatter":
            let xId = settings["x_metric_id"]?.string, yId = settings["y_metric_id"]?.string
            let lower = metric(yId)?["higher_is_better"]?.bool == false
            kind = .scatter
            title = "\(shortName(yId)) vs \(shortName(xId))"
            seriesName = shortName(yId)
            xLabel = label(xId)
            yLabel = label(yId)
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
            points = []
        }
    }

    /// Each set's (or the instance's) metric values without splits; skipped sets left out.
    static func rows(_ instance: JSONValue) -> [[String: Double]] {
        let read = { (metrics: [JSONValue]) -> [String: Double] in
            var values: [String: Double] = [:]
            for row in metrics where (row["split_id"]?.string ?? "").isEmpty {
                guard let id = row["metric_id"]?.string ?? row["metric_definition_id"]?.string,
                      let value = row["value"]?.number ?? row["value"]?.string.flatMap(Double.init) else { continue }
                values[id] = value
            }
            return values
        }
        if instance["has_sets"]?.bool == true, let sets = instance["sets"]?.array {
            return sets.filter { $0["status"]?.string != "skipped" }.map { read($0["metrics"]?.array ?? []) }
        }
        return [read(instance["metrics"]?.array ?? [])]
    }
}
