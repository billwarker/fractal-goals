import Charts
import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// A chart card whose whole face expands it, with the expand glyph in its top-right corner; without
/// `onExpand`, a plain frame. The box (border, padding, height) is the caller's.
/// @web common/ExpandableChartFrame
struct ExpandableChartFrame<Content: View>: View {
    let label: String
    let onExpand: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        content
            .overlay(alignment: .topTrailing) {
                if onExpand != nil {
                    FGIcon(WebIcons.expand, size: ChartFrameWeb.expandIcon).foregroundStyle(Palette.textMuted)
                        .padding(ChartFrameWeb.expandInset).allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { onExpand?() }
            .accessibilityElement(children: onExpand == nil ? .contain : .ignore)
            .accessibilityLabel(onExpand == nil ? "" : label)
            .accessibilityAddTraits(onExpand == nil ? [] : .isButton)
    }
}

/// A compact chart with its one-line caption beneath (what it plots, and over how many sessions).
/// @web analytics/CompactChartFrame
struct CompactChartFrame<Content: View>: View {
    let caption: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            // Room above the plot for the top tick's label.
            content.padding(.top, Metric.spacing("xs")).frame(maxHeight: .infinity)
            if let caption, !caption.isEmpty {
                FGText(caption, size: .xxs, tone: .muted).lineLimit(1).truncationMode(.tail)
            }
        }
    }
}

enum ChartFrameWeb {
    static let expandIcon: CGFloat = 14 // web: client/src/components/common/ExpandableChartFrame.jsx ExpandIcon size
    static let expandInset: CGFloat = 6 // web: client/src/components/common/ExpandableChartFrame.module.css .icon
    static let compactHeight: CGFloat = 180 // web: client/src/components/goalCharts/GoalCharts.module.css .compactFrame
    static let markerIcon: CGFloat = 24 // web: client/src/components/analytics/GoalMarkerLayer.jsx ICON_SIZE
    static let compactYTicks = 3 // web: client/src/components/analytics/chartDensityOptions.js COMPACT_TICKS
    static let compactXTicks = 4 // web: client/src/components/analytics/chartDensityOptions.js COMPACT_TICKS
}

/// Where a goal marker stands on a chart: at each of its rules, and at the chart's edge (`fallback`) on an
/// axis it has no rule for, as GoalMarkerLayer places a one-rule marker on the plot's right or top edge.
struct GoalMarkPlacement<X: Plottable & Comparable>: Identifiable {
    let id: String
    let x: X
    let y: Double
    let marker: GoalMarkers.Marker

    var label: String {
        let thresholds = marker.rules.map { "\($0.symbol) \(ProgressAggregations.format($0.value))" }.joined(separator: ", ")
        return "\(marker.goal["goal_name"]?.string ?? "Goal") (\(thresholds))"
    }

    /// The markers that land on this chart, `x` from the rule on axis "x" (or `xEdge`), y from the rule on
    /// a value axis (or `yEdge`). Markers whose only rule is on x, on a chart with no x value axis, are left out.
    static func place(_ markers: [GoalMarkers.Marker], x: (GoalMarkers.Rule?) -> X?, yEdge: Double) -> [GoalMarkPlacement] {
        markers.compactMap { marker in
            let xRule = marker.rules.first { $0.scaleID == "x" }
            let yRule = marker.rules.first { $0.scaleID != "x" }
            guard let xValue = x(xRule) else { return nil }
            return GoalMarkPlacement(id: marker.key, x: xValue, y: yRule?.value ?? yEdge, marker: marker)
        }
    }
}

/// GoalMarkerLayer: each goal at its threshold, drawn as its level's icon (the completed colours once done).
/// @web analytics/GoalMarkerLayer
struct GoalMarkerSymbol: View {
    let goal: JSONValue
    let levels: GoalLevels
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let completed = goal["completed"]?.bool == true
        GoalIcon(shape: levels.icon(for: goal),
                 color: Color(hex: completed ? levels.completedColor(dark: dark) : levels.color(for: goal, dark: dark)),
                 secondaryColor: Color(hex: completed ? levels.completedSecondaryColor(dark: dark) : levels.secondaryColor(for: goal, dark: dark)),
                 isSmart: goal["is_smart"]?.bool == true, size: ChartFrameWeb.markerIcon)
            .frame(width: ChartFrameWeb.markerIcon, height: ChartFrameWeb.markerIcon)
    }
}

/// The goal markers as chart content, above the data.
@ChartContentBuilder
func goalMarks<X: Plottable & Comparable>(_ placements: [GoalMarkPlacement<X>], levels: GoalLevels) -> some ChartContent {
    ForEach(placements) { placement in
        PointMark(x: .value("Goal", placement.x), y: .value("Threshold", placement.y))
            .symbol { GoalMarkerSymbol(goal: placement.marker.goal, levels: levels) }
            .accessibilityLabel(placement.label)
    }
}

extension View {
    /// A compact tick: a faint gridline and a 10 pt muted label.
    @AxisMarkBuilder static func compactMark(_ value: AxisValue) -> some AxisMark {
        AxisGridLine().foregroundStyle(Palette.border)
        AxisValueLabel { FGText(tickText(value), size: .xxs, tone: .muted) }
    }

    /// A tick's label: a number as the app formats values, a date as "Nov 14".
    static func tickText(_ value: AxisValue) -> String {
        if let number = value.as(Double.self) { return ProgressAggregations.format(number) }
        if let date = value.as(Date.self) { return date.formatted(.dateTime.month(.abbreviated).day()) }
        return ""
    }

    /// chartDensityOptions' compact axes: at most three value ticks on the left and four along the bottom,
    /// 10 pt, no axis titles, faint gridlines. Given the values each numeric axis shows, its ticks are round
    /// numbers covering them (as Chart.js's are), a flat run of values included. A chart on the page grid
    /// (expanded) keeps its own axes.
    @ViewBuilder func compactChartAxes(_ compact: Bool, y: [Double] = [], x: [Double] = []) -> some View {
        if compact {
            let yTicks = y.isEmpty ? nil : GridSnap.niceTicks(y.min()!, y.max()!, maxCount: ChartFrameWeb.compactYTicks - 1)
            let xTicks = x.isEmpty ? nil : GridSnap.niceTicks(x.min()!, x.max()!, maxCount: ChartFrameWeb.compactXTicks - 1)
            self
                .modifier(CompactDomain(y: yTicks, x: xTicks))
                .chartYAxis {
                    if let yTicks {
                        AxisMarks(position: .leading, values: yTicks) { value in Self.compactMark(value) }
                    } else {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: ChartFrameWeb.compactYTicks)) { value in Self.compactMark(value) }
                    }
                }
                .chartXAxis {
                    if let xTicks {
                        AxisMarks(position: .bottom, values: xTicks) { value in Self.compactMark(value) }
                    } else {
                        AxisMarks(position: .bottom, values: .automatic(desiredCount: ChartFrameWeb.compactXTicks)) { value in Self.compactMark(value) }
                    }
                }
        } else {
            self
        }
    }
}

/// A compact chart's numeric axes spanning their round ticks.
private struct CompactDomain: ViewModifier {
    let y: [Double]?
    let x: [Double]?

    func body(content: Content) -> some View {
        switch (y, x) {
        case let (y?, x?): content.chartYScale(domain: y.first!...y.last!).chartXScale(domain: x.first!...x.last!)
        case let (y?, nil): content.chartYScale(domain: y.first!...y.last!)
        case let (nil, x?): content.chartXScale(domain: x.first!...x.last!)
        default: content
        }
    }
}
