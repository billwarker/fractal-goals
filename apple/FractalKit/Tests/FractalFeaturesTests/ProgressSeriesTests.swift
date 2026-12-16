import FractalAPI
import Testing
@testable import FractalFeatures

@Suite("The Progress chart's points, as ScatterPlot and MetricTrendsChart reduce sets")
struct ProgressSeriesTests {
    let definition: JSONValue = ["metric_definitions": [["id": "tempo", "name": "Tempo", "unit": "bpm"], ["id": "reps", "name": "Reps"]]]
    let instance: JSONValue = ["id": "i1", "has_sets": true, "session_date": "2026-11-20T10:00:00Z", "sets": [
        ["metrics": [["metric_id": "tempo", "value": 160], ["metric_id": "reps", "value": 4]]],
        ["metrics": [["metric_id": "tempo", "value": 170], ["metric_id": "reps", "value": 6]]],
        ["status": "skipped", "metrics": [["metric_id": "tempo", "value": 200], ["metric_id": "reps", "value": 9]]],
    ]]

    @Test func scatterTakesTheTopSetByTheYMetric() {
        let series = ProgressSeries(["activity_definition": definition, "current_instance_id": "i1", "instances": [instance],
                                     "chart_settings": ["kind": "scatter", "x_metric_id": "tempo", "y_metric_id": "reps", "set_aggregation": "top"]])
        #expect(series.points.map { [$0.x, $0.y] } == [[170, 6]])
        #expect(series.points.first?.current == true)
        #expect(series.xLabel == "Tempo (bpm)")
    }

    @Test func averagesAndTrends() {
        let average = ProgressSeries(["activity_definition": definition, "instances": [instance],
                                      "chart_settings": ["kind": "scatter", "x_metric_id": "tempo", "y_metric_id": "reps", "set_aggregation": "average"]])
        #expect(average.points.map { [$0.x, $0.y] } == [[165, 5]])
        let trend = ProgressSeries(["activity_definition": definition, "instances": [instance],
                                    "chart_settings": ["kind": "activity_trend", "metric_id": "tempo", "set_aggregation": "top"]])
        #expect(trend.points.map(\.y) == [170])
        #expect(trend.title == "Tempo over time")
        #expect(trend.seriesName == "Tempo")
    }
}

/// normalizeVisualizationState for the saved views the phone draws.
@Suite("Saved Analytics views on a goal")
struct SavedViewChartTests {
    @Test func legacyFieldsThenKeyedState() {
        let layout: JSONValue = ["type": "analytics_view", "version": 1, "profile": [
            "selectedCategory": "activities", "selectedVisualization": "lineGraph", "selectedActivity": ["id": "scales"],
            "selectedMetric": ["id": "tempo"], "setsHandling": "average",
            "visualizationStateByKey": ["activities:metricTrends": ["setsHandling": "top"]],
        ]]
        let view = SavedViewChart(layout: layout)
        #expect(view.visualization == "metricTrends")
        #expect(view.drawsNatively)
        #expect(view.state["metrics"] == ["tempo"])
        #expect(view.state["setsHandling"] == "top")
    }

    @Test func goalAndSessionChartsStayInAnalytics() {
        let layout: JSONValue = ["version": 3, "selected_window_id": "w", "window_states": ["w": ["selectedCategory": "sessions", "selectedVisualization": "streaks"]]]
        #expect(!SavedViewChart(layout: layout).drawsNatively)
    }
}
