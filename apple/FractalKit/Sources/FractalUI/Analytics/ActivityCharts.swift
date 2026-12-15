import Charts
import FractalDesign
import FractalFeatures
import SwiftUI

// One activity's charts, drawn the same wherever they appear: Analytics, a goal's charts, and the session's
// Progress chart (as the web's ScatterPlot and MetricTrendsChart serve all three).

/// ScatterPlot's points: the series colour at 70% with a 1 pt rim; the highlighted session's point 2 pt
/// larger, rimmed in `highlight`. Shape symbols, not a view per point, so hundreds of sessions lay out quickly.
/// @web analytics/ScatterPlot
@ChartContentBuilder
func scatterPointMarks(_ series: ProgressSeries, color: Color, highlight: Color) -> some ChartContent {
    ForEach(series.points) { point in
        let side = point.current ? SidePaneWeb.scatterCurrentSide : SidePaneWeb.scatterPointSide
        PointMark(x: .value(series.xLabel, point.x), y: .value(series.yLabel, point.y))
            .symbol(.circle).symbolSize(CGSize(width: side, height: side))
            .foregroundStyle(color.opacity(SidePaneWeb.pointAlpha))
        PointMark(x: .value(series.xLabel, point.x), y: .value(series.yLabel, point.y))
            .symbol(RingSymbol(lineWidth: point.current ? SidePaneWeb.scatterCurrentRim : SidePaneWeb.scatterRim))
            .symbolSize(CGSize(width: side, height: side))
            .foregroundStyle(point.current ? highlight : color)
    }
}

/// A saved view's scatter of two metrics, with the activity's goals marked at their thresholds.
/// @web analytics/ScatterPlot
struct ScatterChart: View {
    let series: ProgressSeries
    let color: Color
    let levels: GoalLevels
    var markers: [GoalMarkers.Marker] = []
    @State private var snap = GridSnapLayout()
    @State private var selected: Int?
    @Environment(\.gridSnap) private var grid
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let xs = series.points.map(\.x), ys = series.points.map(\.y)
        // A goal with no rule on an axis stands at that axis's far edge (GoalMarkerLayer: area.right / area.top).
        let xEdge = (xs + markers.flatMap { $0.rules.filter { $0.scaleID == "x" }.map(\.value) }).max() ?? 0
        let yEdge = (ys + markers.flatMap { $0.rules.filter { $0.scaleID == "y" }.map(\.value) }).max() ?? 0
        let placements = GoalMarkPlacement<Double>.place(markers, x: { $0?.value ?? xEdge }, yEdge: yEdge)
        Chart {
            scatterPointMarks(series, color: color, highlight: Palette.textPrimary.color(dark: scheme == .dark))
            goalMarks(placements, levels: levels)
            if let selected, series.points.indices.contains(selected) {
                let point = series.points[selected]
                PointMark(x: .value(series.xLabel, point.x), y: .value(series.yLabel, point.y))
                    .symbolSize(0)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        ChartTooltip(title: ChartTooltip.title(point.date), lines: [
                            "\(series.xLabel): \(ProgressAggregations.format(point.x))", "\(series.yLabel): \(ProgressAggregations.format(point.y))",
                        ])
                    }
            }
        }
        .chartScrubbing($selected, count: series.points.count, alongX: false, enabled: grid != nil) { proxy, index in
            proxy.position(for: (series.points[index].x, series.points[index].y))
        }
        .compactChartAxes(grid == nil, y: ys + placements.map(\.y), x: xs + placements.map(\.x))
        .gridChart(snap, key: "scatter:\(series.points.count):\(placements.count)", values: ys + placements.map(\.y))
        .chartXScale(domain: .automatic(includesZero: false))
        .chartYScale(domain: .automatic(includesZero: false))
        .modifier(AxisTitles(x: series.xLabel, y: series.yLabel, shown: grid != nil))
    }
}

/// Axis titles on the full chart; a compact chart has none (chartDensityOptions).
struct AxisTitles: ViewModifier {
    let x: String
    let y: String
    let shown: Bool

    func body(content: Content) -> some View {
        if shown {
            content.chartXAxisLabel(x).chartYAxisLabel(y)
        } else {
            content
        }
    }
}

/// Each trend metric over the sessions, with the activity's goals marked at their thresholds.
/// @web analytics/visualizations/activities/MetricTrends
struct TrendLinesChart: View {
    struct Mark: Identifiable {
        let id: String
        let label: String
        let date: Date
        let value: Double
    }

    let lines: [(label: String, points: [ProgressSeries.Point])]
    let palette: [Color]
    let levels: GoalLevels
    var markers: [GoalMarkers.Marker] = []
    @State private var snap = GridSnapLayout()
    /// The mark touched in the expanded chart; its tooltip lists every line on that date.
    @State private var selected: Int?
    @Environment(\.gridSnap) private var grid

    private var marks: [Mark] {
        lines.flatMap { line in
            line.points.map { Mark(id: "\(line.label):\($0.instanceId)", label: line.label, date: Date(timeIntervalSince1970: $0.x), value: $0.y) }
        }
    }

    var body: some View {
        let labels = lines.map(\.label)
        let colors = Array(palette.prefix(max(1, labels.count)))
        let marks = marks
        // Over sessions there is no x rule: a goal stands at the latest session, on its value.
        let last = marks.map(\.date).max() ?? Date()
        let placements = GoalMarkPlacement<Date>.place(markers, x: { $0 == nil ? last : nil }, yEdge: marks.map(\.value).max() ?? 0)
        Chart {
            ForEach(marks) { mark in
                LineMark(x: .value("Session", mark.date), y: .value("Value", mark.value), series: .value("Metric", mark.label))
                    .foregroundStyle(by: .value("Metric", mark.label))
                PointMark(x: .value("Session", mark.date), y: .value("Value", mark.value))
                    .foregroundStyle(by: .value("Metric", mark.label))
                    .symbolSize(20)
            }
            goalMarks(placements, levels: levels)
            if let selected, marks.indices.contains(selected) {
                let date = marks[selected].date
                RuleMark(x: .value("Session", date))
                    .foregroundStyle(Palette.textMuted)
                    .lineStyle(StrokeStyle(lineWidth: SidePaneWeb.hairline))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        ChartTooltip(title: ChartTooltip.title(date), lines: marks.filter { $0.date == date }
                            .map { "\($0.label): \(ProgressAggregations.format($0.value))" })
                    }
            }
        }
        .chartScrubbing($selected, count: marks.count, alongX: true, enabled: grid != nil) { proxy, index in
            proxy.position(forX: marks[index].date).map { CGPoint(x: $0, y: 0) }
        }
        .compactChartAxes(grid == nil, y: marks.map(\.value) + placements.map(\.y))
        .gridChart(snap, key: "trend:\(marks.count):\(placements.count)", values: marks.map(\.value) + placements.map(\.y))
        .chartYScale(domain: .automatic(includesZero: false))
        .chartForegroundStyleScale(domain: labels, range: colors)
        .chartLegend(grid == nil ? .hidden : .automatic)
    }
}
