import Charts
import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// GoalChartsCarousel: the goal's charts one at a time (‹ ›, a dot each), "+ Add chart" from the
/// saved views, and "Remove this chart" on an attached one. The threshold chart is drawn here; a saved
/// view, being an Analytics chart, opens in Analytics.
struct GoalChartsCarousel: View {
    let model: GoalDetailModel
    let run: (@escaping () async throws -> Void) -> Void
    @Binding var path: [Route]
    @State private var charts: CachedRead?
    @State private var views: CachedRead?
    @State private var index = 0
    @State private var adding = false
    @State private var expandedItem: ExpandedChartItem?

    struct ExpandedChartItem: Identifiable {
        let id: String
        let name: String
        let dashboardId: String?
        let layout: JSONValue?
    }

    var body: some View {
        let items = model.chartItems(charts?.value)
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack(spacing: Metric.spacing("sm")) {
                Text("Analytics").font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textPrimary)
                    .frame(minHeight: ComponentSpecs.buttonSecondarySm.root.height)
                    .fgDropdown(isPresented: $adding, width: Self.addMenuWidth, align: .right, margin: 8) {
                        addMenu(attached: Set(items.compactMap(\.dashboardId)))
                    }
                Spacer()
                if items.count > 1 {
                    Button { index = (index - 1 + items.count) % items.count } label: { Image(systemName: "chevron.left").frame(width: 32, height: 32) }
                        .accessibilityLabel("Previous chart")
                    HStack(spacing: Metric.spacing("xs")) {
                        ForEach(items.indices, id: \.self) { i in
                            Circle().fill(i == index ? Palette.brand : Palette.border).frame(width: 6, height: 6)
                        }
                    }
                    .accessibilityElement().accessibilityLabel("Chart \(index + 1) of \(items.count)")
                    Button { index = (index + 1) % items.count } label: { Image(systemName: "chevron.right").frame(width: 32, height: 32) }
                        .accessibilityLabel("Next chart")
                }
                Button("+ Add chart") {
                    if views == nil {
                        let read = model.makeAnalyticsViews()
                        views = read
                        Task { await read.load() }
                    }
                    adding.toggle()
                }
                .font(Metric.font("xs", weight: .medium)).foregroundStyle(Palette.textSecondary)
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            if items.isEmpty {
                Text("Track this goal with a saved analytics chart.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            } else {
                let item = items[min(index, items.count - 1)]
                // .nameRow: the chart's name, and "Remove this chart" on an attached view.
                HStack(spacing: Metric.spacing("sm")) {
                    FGText(item.name, size: .xs, tone: .secondary).lineLimit(1)
                    Spacer()
                    if let id = item.dashboardId {
                        Button("Remove this chart") {
                            run { try await model.detachChart(id); index = 0; await charts?.load() }
                        }
                        .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    }
                }
                let natively = item.dashboardId == nil || SavedViewChart(layout: item.layout).drawsNatively
                if natively {
                    // .compactFrame in ExpandableChartFrame: the whole card expands the chart.
                    ExpandableChartFrame(label: "Expand chart: \(item.name)", onExpand: {
                        expandedItem = ExpandedChartItem(id: item.key, name: item.name, dashboardId: item.dashboardId, layout: item.layout)
                    }) {
                        Group {
                            if item.dashboardId == nil {
                                ConditionChart(model: model, height: nil)
                            } else {
                                SavedViewChartView(evidence: model.makeActivityEvidence, conditions: model.makeGoalConditions,
                                                   levels: model.levels, view: SavedViewChart(layout: item.layout), height: nil)
                                    .id(item.key)
                            }
                        }
                        .padding(Metric.spacing("xs"))
                        .frame(height: ChartFrameWeb.compactHeight)
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: SidePaneWeb.hairline))
                    }
                } else {
                    Button { path.append(.analytics(rootId: model.rootId, viewId: item.dashboardId)) } label: {
                        Label("Open this view in Analytics", systemImage: "chart.xyaxis.line")
                            .font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.brand)
                            .frame(maxWidth: .infinity, minHeight: 120)
                            .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .task {
            let read = model.makeCharts()
            charts = read
            let saved = model.makeAnalyticsViews()
            views = saved
            async let loadCharts: Void = read.load()
            async let loadViews: Void = saved.load()
            _ = await (loadCharts, loadViews)
        }
        .expandedChart(item: $expandedItem) { item in
            ExpandedGoalChartSheet(item: item, model: model, run: run, path: $path)
        }
    }

    private static let addMenuWidth: CGFloat = 280 // web: client/src/hooks/useAnchoredPortalPosition.js maxWidth

    private func addMenu(attached: Set<String>) -> some View {
        let candidates = (views?.value?.array ?? views?.value?["data"]?.array ?? views?.value?["dashboards"]?.array ?? [])
            .filter { !attached.contains($0["id"]?.string ?? "") }
        return FGDropdownMenu {
            if views?.value != nil && candidates.isEmpty {
                Text("No saved views to add. Save a view in Analytics first.")
                    .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    .padding(Metric.spacing("md"))
            } else if views?.value == nil {
                Text(views?.failure ?? "Loading…")
                    .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    .padding(Metric.spacing("md"))
            } else {
                ForEach(Array(candidates.enumerated()), id: \.offset) { idx, view in
                    let problem = GoalDetailModel.attachProblem(view)
                    FGDropdownMenuItem(view["name"]?.string ?? "", first: idx == 0) {
                        guard problem == nil, let id = view["id"]?.string else { return }
                        adding = false
                        run { try await model.attachChart(id); await charts?.load() }
                    }
                    .disabled(problem != nil)
                }
            }
        }
    }
}

/// ConditionProgressChart (compact): each contributing session against the threshold's dashed line.
struct ConditionChart: View {
    let model: GoalDetailModel
    /// nil fills the space it's given (the expanded chart).
    var height: CGFloat? = 180
    @State private var read: CachedRead?
    /// The goals on the condition's activity, marked on the chart (this goal first).
    @State private var goals: CachedRead?
    @State private var snap = GridSnapLayout()
    /// The session touched in the expanded chart.
    @State private var selected: Int?
    @Environment(\.gridSnap) private var grid

    var body: some View {
        let payload = read?.value
        let condition = payload?["condition"].present
        let built = GoalConditionSeries.build(condition: condition, instances: payload?["instances"]?.array ?? [],
                                              activity: payload?["activity_definition"].present)
        let palette = [Color(hex: "#3b82f6"), Color(hex: "#22c55e")]
        // ConditionProgressChart's goalScales: a running total or count shares no axis with a goal on one session.
        let scales = condition?["kind"]?.string == "single_session"
            ? Dictionary(built.series.enumerated().map { ($1.id, "y\($0)") }, uniquingKeysWith: { first, _ in first }) : [:]
        let markers = GoalMarkers.chartMarkers(goals?.value?["goals"]?.array ?? [], goalId: model.goalId, scaleByMetricId: scales,
                                               setsHandling: GoalMarkers.setsHandling(for: condition) ?? "top",
                                               series: built.series.map { (id: $0.id, threshold: $0.threshold, op: $0.op) })
        let placements = GoalMarkPlacement<Date>.place(markers, x: { $0 == nil ? built.points.last?.date : nil },
                                                       yEdge: built.series.flatMap { $0.data.compactMap { $0 } }.max() ?? 0)
        Group {
            if payload == nil {
                Text(read?.failure == nil ? "Loading chart…" : "This chart couldn’t load.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            } else if payload?["condition"].present == nil {
                Text("This goal has no threshold to chart.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            } else {
                Chart {
                    ForEach(Array(built.series.enumerated()), id: \.offset) { index, series in
                        ForEach(Array(zip(built.points, series.data).enumerated()), id: \.offset) { _, row in
                            if let value = row.1 {
                                LineMark(x: .value("Session", row.0.date), y: .value(series.label, value), series: .value("Series", series.id))
                                    .foregroundStyle(palette[index % 2])
                                PointMark(x: .value("Session", row.0.date), y: .value(series.label, value))
                                    .foregroundStyle(palette[index % 2]).symbolSize(24)
                            }
                        }
                        if index == 0, let selected, built.points.indices.contains(selected) {
                            RuleMark(x: .value("Session", built.points[selected].date))
                                .foregroundStyle(Palette.textMuted)
                                .lineStyle(StrokeStyle(lineWidth: SidePaneWeb.hairline))
                                .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                                    ChartTooltip(title: ChartTooltip.title(built.points[selected].date), lines: built.series.compactMap { line in
                                        line.data[selected].map { "\(line.label): \(ProgressAggregations.format($0))\(line.unit.isEmpty ? "" : " \(line.unit)")" }
                                    })
                                }
                        }
                        // thresholdAnnotations: a line for each threshold, unseen where a goal marker stands on it
                        // (there only so the axis reaches the marker).
                        if let threshold = series.threshold {
                            let marked = GoalMarkers.isMarked(markers, scaleID: "y\(index)", value: threshold)
                            RuleMark(y: .value("Threshold", threshold))
                                .foregroundStyle(palette[index % 2].opacity(marked ? 0 : 1))
                                .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
                                .annotation(position: .top, alignment: .leading) {
                                    if !marked && grid != nil {
                                        Text("\(GoalCondition.symbols[series.op ?? ""] ?? "") \(ProgressAggregations.format(threshold))\(series.unit.isEmpty ? "" : " \(series.unit)")")
                                            .font(Metric.font(size: 10)).foregroundStyle(palette[index % 2])
                                    }
                                }
                        }
                    }
                    goalMarks(placements, levels: model.levels)
                }
                .chartScrubbing($selected, count: built.points.count, alongX: true, enabled: grid != nil) { proxy, index in
                    proxy.position(forX: built.points[index].date).map { CGPoint(x: $0, y: 0) }
                }
                .compactChartAxes(grid == nil, y: built.series.flatMap { $0.data.compactMap { $0 } + ($0.threshold.map { [$0] } ?? []) }
                                  + placements.map(\.y))
                .gridChart(snap, key: "condition:\(built.points.count)",
                           values: built.series.flatMap { $0.data.compactMap { $0 } + ($0.threshold.map { [$0] } ?? []) })
                .chartYScale(domain: .automatic(includesZero: false))
                .chartLegend(grid == nil ? .hidden : .automatic)
                .frame(height: height)
                .accessibilityLabel(built.series.first.map { "\($0.label) over sessions" } ?? "Progress chart")
            }
        }
        .task {
            let next = model.makeConditionEvidence()
            read = next
            await next.load()
            if let activityId = next.value?["activity_definition"]?["id"]?.string {
                let marked = model.makeGoalConditions(activityId: activityId)
                goals = marked
                await marked.load()
            }
        }
    }
}

/// ExpandedGoalChart: a goal's chart over the whole screen on the page grid (ExpandedChartFrame), with
/// "Set goal", which creates a child goal with a threshold condition from the chart.
struct ExpandedGoalChartSheet: View {
    let item: GoalChartsCarousel.ExpandedChartItem
    let model: GoalDetailModel
    let run: (@escaping () async throws -> Void) -> Void
    @Binding var path: [Route]
    @Environment(\.dismiss) private var dismiss
    @State private var settingGoal = false
    @State private var goalName = ""
    @State private var targetValue = ""
    @State private var deadline = ""

    var body: some View {
        let saved = SavedViewChart(layout: item.layout)
        let charted = item.dashboardId == nil || saved.drawsNatively
        ExpandedChartFrame(title: item.name, closeLabel: "Back to goal", onClose: { dismiss() }) {
            if charted, model.canAddChild, model.childTypes.first != nil {
                Button("Set goal") {
                    goalName = item.name
                    settingGoal = true
                }
                .buttonStyle(.fg(.secondary, size: .sm))
            }
        } chart: {
            if item.dashboardId == nil {
                ConditionChart(model: model, height: nil)
            } else if saved.drawsNatively {
                SavedViewChartView(evidence: model.makeActivityEvidence, conditions: model.makeGoalConditions,
                                   levels: model.levels, view: saved, height: nil)
            } else {
                Button {
                    dismiss()
                    path.append(.analytics(rootId: model.rootId, viewId: item.dashboardId))
                } label: {
                    Label("Open full view in Analytics", systemImage: "chart.xyaxis.line")
                        .font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.brand)
                        .frame(maxWidth: .infinity, minHeight: 160)
                        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                }
                .buttonStyle(.plain)
            }
        }
        .fgModal(isPresented: $settingGoal) {
            WebModal(title: "Create child goal from chart", primary: "Create Goal",
                     primaryDisabled: goalName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                     primaryAction: { createGoal(activityId: saved.activityId) }) {
                VStack(alignment: .leading, spacing: 10) {
                    FormField(label: "Goal name", text: $goalName, placeholder: "Target goal")
                    FormField(label: "Target value (optional)", text: $targetValue, placeholder: "e.g. 100")
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        Text("Deadline").font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textPrimary)
                        DateField(day: $deadline)
                    }
                }
            }
        }
    }

    private func createGoal(activityId: String?) {
        guard let childType = model.childTypes.first else { return }
        var values = GoalFormValues()
        values.name = goalName.trimmingCharacters(in: .whitespacesAndNewlines)
        values.deadline = deadline
        if let activityId, !targetValue.isEmpty, Double(targetValue) != nil {
            values.completionCondition = "activity_threshold"
            var draft = GoalCondition.Draft()
            draft.activityId = activityId
            if let firstMetric = model.activities[activityId]?["metric_definitions"]?.array?.first?["id"]?.string {
                draft.rules = [GoalCondition.Rule(metricId: firstMetric, op: ">=", value: targetValue)]
            }
            values.conditionDraft = draft
        }
        run {
            _ = try await model.createChild(type: childType, values: values)
            settingGoal = false
            dismiss()
        }
    }
}

/// A saved view about one activity, drawn as the Progress pane draws its chart: a scatter of two
/// metrics, or each trend metric over the sessions, with the activity's goals marked at their thresholds.
struct SavedViewChartView: View {
    /// One activity's evidence (GET /activities/{id}/analytics-evidence).
    let evidence: (String) -> CachedRead
    /// The goals on an activity (GET goals/conditions), marked on the chart.
    let conditions: (String) -> CachedRead
    let levels: GoalLevels
    let view: SavedViewChart
    /// nil fills the space it's given (the compact frame, or the expanded chart).
    var height: CGFloat? = 180
    @State private var read: CachedRead?
    @State private var goals: CachedRead?
    @Environment(\.gridSnap) private var grid

    var body: some View {
        let palette = [Color(hex: "#3b82f6"), Color(hex: "#22c55e"), Color(hex: "#f59f4d")]
        let lines = read?.value.map(view.series) ?? []
        let goalRows = goals?.value?["goals"]?.array ?? []
        let handling = view.state["setsHandling"]?.string ?? "top"
        Group {
            if read?.value == nil {
                Text(read?.failure == nil ? "Loading chart…" : "This chart couldn’t load.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            } else if lines.allSatisfy({ $0.series.points.isEmpty }) {
                Text("Nothing to chart yet.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            } else if let scatter = lines.first?.series, scatter.kind == .scatter {
                // ScatterPlot's goalScales: the x metric on "x", the y metric on "y".
                var scales: [String: String] = [:]
                let _ = view.state["metricX"]?.string.map { scales[$0] = "x" }
                let _ = view.state["metricY"]?.string.map { scales[$0] = "y" }
                CompactChartFrame(caption: grid == nil ? caption(scatter.title, scatter.points) : nil) {
                    ScatterChart(series: scatter, color: palette[0], levels: levels,
                                 markers: GoalMarkers.markers(goalRows, scaleByMetricId: scales, setsHandling: handling))
                }
                .frame(height: height)
            } else {
                // MetricTrends: each metric on its own value axis ("y0", "y1"), so a goal is marked on one of them.
                let metricIds = trendMetricIds
                let scales = Dictionary(metricIds.enumerated().map { ($1, "y\($0)") }, uniquingKeysWith: { first, _ in first })
                CompactChartFrame(caption: grid == nil ? caption(lines.map(\.label).joined(separator: ", "), lines.first?.series.points ?? []) : nil) {
                    TrendLinesChart(lines: lines.map { ($0.label, $0.series.points) }, palette: palette, levels: levels,
                                    markers: GoalMarkers.markers(goalRows, scaleByMetricId: scales, setsHandling: handling))
                }
                .frame(height: height)
            }
        }
        .accessibilityLabel(lines.map(\.label).filter { !$0.isEmpty }.joined(separator: ", "))
        .task {
            guard let activityId = view.activityId else { return }
            let next = evidence(activityId)
            let marked = conditions(activityId)
            read = next
            goals = marked
            async let loadEvidence: Void = next.load()
            async let loadGoals: Void = marked.load()
            _ = await (loadEvidence, loadGoals)
        }
    }

    /// The trend chart's metrics as the goal rules name them (the Yield line is "yield").
    private var trendMetricIds: [String] {
        (view.state["metrics"]?.array ?? []).compactMap(\.string).map { $0 == "__yield__" ? "yield" : $0 }
    }

    /// CompactChartFrame's caption: what the chart plots, and over how many sessions.
    private func caption(_ title: String, _ points: [ProgressSeries.Point]) -> String {
        let sessions = Set(points.map(\.instanceId)).count
        return "\(title) · \(sessions) session\(sessions == 1 ? "" : "s")"
    }
}

private struct ScatterChart: View {
    let series: ProgressSeries
    let color: Color
    let levels: GoalLevels
    var markers: [GoalMarkers.Marker] = []
    @State private var snap = GridSnapLayout()
    @State private var selected: Int?
    @Environment(\.gridSnap) private var grid

    var body: some View {
        let xs = series.points.map(\.x), ys = series.points.map(\.y)
        // A goal with no rule on an axis stands at that axis's far edge (GoalMarkerLayer: area.right / area.top).
        let xEdge = (xs + markers.flatMap { $0.rules.filter { $0.scaleID == "x" }.map(\.value) }).max() ?? 0
        let yEdge = (ys + markers.flatMap { $0.rules.filter { $0.scaleID == "y" }.map(\.value) }).max() ?? 0
        let placements = GoalMarkPlacement<Double>.place(markers, x: { $0?.value ?? xEdge }, yEdge: yEdge)
        Chart {
            ForEach(series.points) { point in
                PointMark(x: .value(series.xLabel, point.x), y: .value(series.yLabel, point.y))
                    .foregroundStyle(color.opacity(0.8)).symbolSize(grid == nil ? 24 : 36)
            }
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
private struct AxisTitles: ViewModifier {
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

private struct TrendLinesChart: View {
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
