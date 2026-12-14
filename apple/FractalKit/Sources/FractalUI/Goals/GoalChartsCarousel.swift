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
                HStack(spacing: Metric.spacing("sm")) {
                    Text(item.name).font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary).lineLimit(1)
                    Spacer()
                    Button {
                        expandedItem = ExpandedChartItem(id: item.key, name: item.name, dashboardId: item.dashboardId, layout: item.layout)
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Expand chart")
                    if let id = item.dashboardId {
                        Button("Remove this chart") {
                            run { try await model.detachChart(id); index = 0; await charts?.load() }
                        }
                        .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    }
                }
                if item.dashboardId == nil {
                    ConditionChart(model: model)
                } else if SavedViewChart(layout: item.layout).drawsNatively {
                    SavedViewChartView(evidence: model.makeActivityEvidence, view: SavedViewChart(layout: item.layout))
                        .id(item.key)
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
    @State private var snap = GridSnapLayout()
    /// The session touched in the expanded chart.
    @State private var selected: Int?
    @Environment(\.gridSnap) private var grid

    var body: some View {
        let payload = read?.value
        let built = GoalConditionSeries.build(condition: payload?["condition"].present, instances: payload?["instances"]?.array ?? [],
                                              activity: payload?["activity_definition"].present)
        let palette = [Color(hex: "#3b82f6"), Color(hex: "#22c55e")]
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
                        if let threshold = series.threshold {
                            RuleMark(y: .value("Threshold", threshold))
                                .foregroundStyle(palette[index % 2])
                                .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
                                .annotation(position: .top, alignment: .leading) {
                                    Text("\(GoalCondition.symbols[series.op ?? ""] ?? "") \(ProgressAggregations.format(threshold))\(series.unit.isEmpty ? "" : " \(series.unit)")")
                                        .font(Metric.font(size: 10)).foregroundStyle(palette[index % 2])
                                }
                        }
                    }
                }
                .chartScrubbing($selected, count: built.points.count, alongX: true, enabled: grid != nil) { proxy, index in
                    proxy.position(forX: built.points[index].date).map { CGPoint(x: $0, y: 0) }
                }
                .gridChart(snap, key: "condition:\(built.points.count)",
                           values: built.series.flatMap { $0.data.compactMap { $0 } + ($0.threshold.map { [$0] } ?? []) })
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: height)
                .accessibilityLabel(built.series.first.map { "\($0.label) over sessions" } ?? "Progress chart")
            }
        }
        .task {
            let next = model.makeConditionEvidence()
            read = next
            await next.load()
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
                SavedViewChartView(evidence: model.makeActivityEvidence, view: saved, height: nil)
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
/// metrics, or each trend metric over the sessions.
struct SavedViewChartView: View {
    /// One activity's evidence (GET /activities/{id}/analytics-evidence).
    let evidence: (String) -> CachedRead
    let view: SavedViewChart
    /// nil fills the space it's given (the expanded chart).
    var height: CGFloat? = 180
    @State private var read: CachedRead?

    var body: some View {
        let palette = [Color(hex: "#3b82f6"), Color(hex: "#22c55e"), Color(hex: "#f59f4d")]
        let lines = read?.value.map(view.series) ?? []
        Group {
            if read?.value == nil {
                Text(read?.failure == nil ? "Loading chart…" : "This chart couldn’t load.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            } else if lines.allSatisfy({ $0.series.points.isEmpty }) {
                Text("Nothing to chart yet.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            } else if let scatter = lines.first?.series, scatter.kind == .scatter {
                ScatterChart(series: scatter, color: palette[0]).frame(height: height)
            } else {
                TrendLinesChart(lines: lines.map { ($0.label, $0.series.points) }, palette: palette).frame(height: height)
            }
        }
        .accessibilityLabel(lines.map(\.label).filter { !$0.isEmpty }.joined(separator: ", "))
        .task {
            guard let activityId = view.activityId else { return }
            let next = evidence(activityId)
            read = next
            await next.load()
        }
    }
}

private struct ScatterChart: View {
    let series: ProgressSeries
    let color: Color
    @State private var snap = GridSnapLayout()
    @State private var selected: Int?
    @Environment(\.gridSnap) private var grid

    var body: some View {
        Chart {
            ForEach(series.points) { point in
                PointMark(x: .value(series.xLabel, point.x), y: .value(series.yLabel, point.y))
                    .foregroundStyle(color.opacity(0.8)).symbolSize(36)
            }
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
        .gridChart(snap, key: "scatter:\(series.points.count)", values: series.points.map(\.y))
        .chartXScale(domain: .automatic(includesZero: false))
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxisLabel(series.xLabel)
        .chartYAxisLabel(series.yLabel)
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
        Chart {
            ForEach(marks) { mark in
                LineMark(x: .value("Session", mark.date), y: .value("Value", mark.value), series: .value("Metric", mark.label))
                    .foregroundStyle(by: .value("Metric", mark.label))
                PointMark(x: .value("Session", mark.date), y: .value("Value", mark.value))
                    .foregroundStyle(by: .value("Metric", mark.label))
                    .symbolSize(20)
            }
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
        .gridChart(snap, key: "trend:\(marks.count)", values: marks.map(\.value))
        .chartYScale(domain: .automatic(includesZero: false))
        .chartForegroundStyleScale(domain: labels, range: colors)
    }
}
