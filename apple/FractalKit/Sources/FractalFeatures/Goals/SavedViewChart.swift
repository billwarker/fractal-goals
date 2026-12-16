import FractalAPI
import Foundation

/// A saved Analytics view on a goal (SavedViewChart.jsx), for the charts the phone draws itself:
/// one activity's scatter plot, metric trends or activity trend, from that activity's evidence.
/// Goal and session charts, and views across activities, still open Analytics.
public struct SavedViewChart: Sendable {
    public let category: String?
    public let visualization: String?
    public let activityId: String?
    public let state: [String: JSONValue]

    static let aliases = ["lineGraph": "metricTrends", "timeByActivity": "activityFrequency", "personalBest": "metricTrends",
                          "metricVolume": "metricTrends"]

    /// sanitizeDashboardLayoutPayload: a saved view keeps its one chart in `profile`; an older dashboard
    /// layout keeps it in `window_states` under `selected_window_id`.
    public static func window(_ layout: JSONValue?) -> JSONValue {
        if layout?["type"]?.string == "analytics_view" { return layout?["profile"] ?? [:] }
        return layout?["window_states"]?[layout?["selected_window_id"]?.string ?? ""] ?? [:]
    }

    public init(layout: JSONValue?) {
        let window = Self.window(layout)
        category = window["selectedCategory"]?.string
        let raw = window["selectedVisualization"]?.string
        let visualization = category == "activities" ? raw.map { Self.aliases[$0] ?? $0 } : raw
        self.visualization = visualization
        activityId = window["selectedActivity"]?["id"]?.string ?? window["selectedActivity"]?.string
        // normalizeVisualizationState: the legacy fields, then the chart's keyed (or unkeyed) state.
        var state: [String: JSONValue] = [:]
        switch visualization {
        case "scatterPlot":
            state = ["setsHandling": window["setsHandling"] ?? "top", "metricX": window["selectedMetricX"]?["id"] ?? window["selectedMetricX"] ?? .null,
                     "metricY": window["selectedMetricY"]?["id"] ?? window["selectedMetricY"] ?? .null]
        case "metricTrends":
            state = ["setsHandling": window["setsHandling"] ?? "top",
                     "metrics": .array([window["selectedMetric"]?["id"] ?? window["selectedMetric"],
                                        window["selectedMetricY2"]?["id"] ?? window["selectedMetricY2"]].compactMap { $0 }.filter { !$0.isNull })]
        default: break
        }
        let key = "\(category ?? ""):\(visualization ?? "")"
        if let keyed = window["visualizationStateByKey"]?[key]?.object {
            state.merge(keyed) { $1 }
        } else if let unkeyed = window["visualizationState"]?.object {
            state.merge(unkeyed) { $1 }
        }
        self.state = state
    }

    /// Whether the phone draws this view (else it opens in Analytics).
    public var drawsNatively: Bool {
        category == "activities" && activityId != nil && ["scatterPlot", "metricTrends", "activityTrends"].contains(visualization ?? "")
    }

    /// The view as one or more Progress-pane series over the activity's evidence.
    public func series(_ evidence: JSONValue) -> [(label: String, series: ProgressSeries)] {
        let base: [String: JSONValue] = ["activity_definition": evidence["activity_definition"] ?? [:], "instances": evidence["instances"] ?? []]
        let handling = state["setsHandling"]?.string ?? "top"
        let make = { (settings: JSONValue) -> ProgressSeries in
            var payload = base
            payload["chart_settings"] = settings
            return ProgressSeries(.object(payload))
        }
        switch visualization {
        case "scatterPlot":
            return [("", make(["kind": "scatter", "x_metric_id": state["metricX"] ?? .null, "y_metric_id": state["metricY"] ?? .null,
                               "set_aggregation": .string(handling)]))]
        case "metricTrends", "activityTrends":
            var metrics = (state["metrics"]?.array ?? []).compactMap(\.string)
            if metrics.isEmpty, let one = state["metric"]?.string ?? state["metricId"]?.string { metrics = [one] }
            if metrics.isEmpty {
                metrics = (evidence["activity_definition"]?["metric_definitions"]?.array ?? []).prefix(1).compactMap { $0["id"]?.string }
            }
            return metrics.map { id in
                let isYield = id == "__yield__" || id == "yield"
                let chart = make(["kind": "activity_trend", "metric_id": isYield ? .null : .string(id),
                                  "trend_series": isYield ? "yield" : .null, "set_aggregation": .string(handling)])
                return (chart.yLabel, chart)
            }
        default:
            return []
        }
    }
}

extension GoalDetailModel {
    /// GET /activities/{id}/analytics-evidence: one activity's recent evidence, for a saved view about it.
    public func makeActivityEvidence(_ activityId: String) -> CachedRead {
        CachedRead(app: app, path: "\(rootId)/activities/\(activityId)/analytics-evidence")
    }
}
