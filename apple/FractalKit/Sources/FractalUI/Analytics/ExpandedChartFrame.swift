import Charts
import FractalDesign
import FractalFeatures
import SwiftUI

/// analytics/ExpandedChartFrame: one chart at full detail, over the whole screen on the page's
/// background grid, with no app header or dock. On iPhone it turns the screen to landscape while open
/// (every other screen stays portrait, OrientationLock). The chart inside reads `gridSnap` to put its
/// plot on the grid's lines (`gridSnapped`, pageGridSnap).
/// @web analytics/ExpandedChartFrame
struct ExpandedChartFrame<Subtitle: View, Actions: View, Chart: View>: View {
    let title: String
    var titleDetail: String? = nil
    let closeLabel: String
    let onClose: () -> Void
    @ViewBuilder var subtitle: Subtitle
    @ViewBuilder var actions: Actions
    @ViewBuilder var chart: Chart
    @State private var gridOrigin: CGPoint = .zero
    @State private var size: CGSize = .zero
    /// What the chart inside reports about itself (its title and caption), for the header.
    @State private var detail: ExpandedChartDetail?
    /// The header and chart show once the screen has turned and the plot has settled on the grid.
    @State private var shown = false
    @State private var chartShown = false
    /// The chart exists once the screen has turned and its size has held still (a phone animates the turn
    /// through in-between sizes), so it's laid out and snapped once, at the size it stays.
    @State private var built = false

    var body: some View {
        let cell = GridPaper.cell(Viewport(width: size.width))
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            // .header in one line, to leave the chart the height: the activity, the chart, what it plots
            // and over how many sessions, then the actions and the way back.
            HStack(alignment: .center, spacing: Metric.spacing("md")) {
                HStack(alignment: .firstTextBaseline, spacing: Metric.spacing("sm")) {
                    HStack(spacing: 0) {
                        FGText(title, size: .md, weight: .semibold).lineLimit(1).layoutPriority(1)
                        if let chartTitle = titleDetail ?? detail?.title {
                            FGText(" · \(chartTitle)", size: .md, tone: .secondary).lineLimit(1)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    if let caption = detail?.caption { FGText(caption, size: .xs, tone: .muted).lineLimit(1) }
                    subtitle
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: Metric.spacing("sm")) {
                    actions
                    Button(closeLabel, action: onClose).buttonStyle(.fg(.ghost, size: .sm))
                }
                .fixedSize()
            }
            .opacity(shown ? 1 : 0)
            // Built only once the screen has turned, so turning it never lays out the chart (with hundreds of
            // points that alone can outlast the system's scene-update watchdog), then drawn while hidden so it
            // has settled on the grid by the time it fades in.
            Group {
                if built {
                    chart
                        .environment(\.gridSnap, GridSnapContext(cell: cell, origin: gridOrigin))
                        .onPreferenceChange(ExpandedChartDetailKey.self) { detail = $0 }
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .opacity(chartShown ? 1 : 0)
        }
        // One grid cell of inset, so the chart sits on the page grid's cells. At the bottom it's taken from the
        // screen's edge, not added to the home indicator's strip (about a cell itself), so the chart gets that
        // height as it does on the web, which has no safe area.
        .padding(cell)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea(.container, edges: .bottom)
        .background {
            // Measured edge to edge, as the grid is ruled from the screen's corner, not the safe area's.
            GridPaper(cell: cell)
                .ignoresSafeArea()
                .onGeometryChange(for: CGRect.self, of: { proxy in
                    let frame = proxy.frame(in: .global), insets = proxy.safeAreaInsets
                    return CGRect(x: frame.minX - insets.leading, y: frame.minY - insets.top,
                                  width: frame.width + insets.leading + insets.trailing,
                                  height: frame.height + insets.top + insets.bottom)
                }) {
                    gridOrigin = $0.origin
                    size = $0.size
                }
        }
        // Starts again on every size change, so it only gets through once the size has held still.
        .task(id: size) {
            guard Self.isReady(size), !shown else { return }
            try? await Task.sleep(for: .milliseconds(ExpandedChartWeb.stableMilliseconds))
            guard !Task.isCancelled else { return }
            built = true
            // A moment for the plot's grid passes, then two fades as on the web: the frame, then the chart.
            try? await Task.sleep(for: .milliseconds(ExpandedChartWeb.settleMilliseconds))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: ExpandedChartWeb.fade)) { shown = true }
            withAnimation(.easeInOut(duration: ExpandedChartWeb.fade).delay(ExpandedChartWeb.fade)) { chartShown = true }
        }
        #if os(iOS)
        .onDisappear { OrientationLock.restorePortrait() }
        #endif
        .modifier(AppearanceFollower())
        .measuresViewport()
    }
}

extension ExpandedChartFrame {
    /// Laid out on a screen it can show: turned to landscape on iPhone (OrientationLock), anything elsewhere.
    static func isReady(_ size: CGSize) -> Bool {
        guard size.width > 0 else { return false }
        #if os(iOS)
        return UIDevice.current.userInterfaceIdiom != .phone || size.width > size.height
        #else
        return true
        #endif
    }
}

/// The chart's own title and caption ("Weight vs Reps", "Weight (Lbs) vs Reps (Count) · 15 sessions"),
/// which a chart in an ExpandedChartFrame hands up for the frame's header line.
struct ExpandedChartDetail: Equatable {
    let title: String
    let caption: String?
}

struct ExpandedChartDetailKey: PreferenceKey {
    static let defaultValue: ExpandedChartDetail? = nil
    static func reduce(value: inout ExpandedChartDetail?, nextValue: () -> ExpandedChartDetail?) {
        value = value ?? nextValue()
    }
}

extension ExpandedChartFrame where Subtitle == EmptyView {
    init(title: String, titleDetail: String? = nil, closeLabel: String, onClose: @escaping () -> Void,
         @ViewBuilder actions: () -> Actions, @ViewBuilder chart: () -> Chart) {
        self.init(title: title, titleDetail: titleDetail, closeLabel: closeLabel, onClose: onClose,
                  subtitle: { EmptyView() }, actions: actions, chart: chart)
    }
}

extension View {
    /// Presents an ExpandedChartFrame over everything, the app's header and dock included. It appears in
    /// place, with no slide up: on iPhone the screen starts turning to landscape first, and the frame
    /// shows its chart once it has.
    func expandedChart<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        modifier(ExpandedChartPresenter(isPresented: isPresented, chart: content))
    }

    /// The same, for `item`.
    func expandedChart<Item: Identifiable, Content: View>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        expandedChart(isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })) {
            if let value = item.wrappedValue { content(value) }
        }
    }
}

private struct ExpandedChartPresenter<Chart: View>: ViewModifier {
    @Binding var isPresented: Bool
    let chart: () -> Chart
    /// The cover's own state, changed without animation so it neither slides up nor down.
    @State private var covering = false

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .fullScreenCover(isPresented: Binding(get: { covering }, set: { isPresented = $0 }), content: chart)
            #else
            .sheet(isPresented: Binding(get: { covering }, set: { isPresented = $0 }), content: chart)
            #endif
            .onChange(of: isPresented, initial: true) { _, open in
                #if os(iOS)
                if open { OrientationLock.allowLandscape() }
                #endif
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) { covering = open }
            }
    }
}

/// The page grid an expanded chart sits on: its cell and where its lines start, in global coordinates.
struct GridSnapContext: Equatable {
    let cell: CGFloat
    let origin: CGPoint
}

extension EnvironmentValues {
    /// Set by ExpandedChartFrame; nil everywhere else, where charts lay out as they like.
    @Entry var gridSnap: GridSnapContext? = nil
}

/// Where a snapped chart puts its plot: how far it moves the chart onto the grid's lines, the plot's size
/// in whole cells, and the y ticks that fill that height with each on a line. A chart owns one (`@State`),
/// sizes its plot from it in `chartPlotStyle` and takes `yTicks` for its y scale and marks.
@MainActor @Observable
final class GridSnapLayout {
    static let maxRestartsPerSecond = 4
    static let pauseMilliseconds = 300

    /// The plot's size, nil until measured (the chart then lays out as it likes).
    private(set) var plotSize: CGSize?
    private(set) var shift: CGSize = .zero
    /// Round y ticks fitted to the plot's height (GridSnap.fittedTicks), nil until measured.
    private(set) var yTicks: [Double]?
    private var measuredFor: String?
    private var passes = 0
    /// When the layout last started again; more than a few restarts a second means the space is still
    /// changing (or the snapped plot keeps changing it), so it pauses, lets the chart lay out as it likes,
    /// then snaps once more at whatever size it has come to.
    private var restarts: [Date] = []
    private var paused = false
    /// Bumped when a pause ends, so the chart measures its plot again even if nothing else moved.
    private(set) var remeasure = 0

    private func pause() {
        paused = true
        plotSize = nil
        shift = .zero
        yTicks = nil
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(GridSnapLayout.pauseMilliseconds))
            guard let self else { return }
            self.restarts = []
            self.measuredFor = nil
            self.paused = false
            self.remeasure += 1
        }
    }

    /// pageGridSnap's passes: measure the plot as laid out, move it onto the next grid lines, take the
    /// longest width whose `xSegments` each span whole cells, and fill the height with round y ticks over
    /// `yRange`, a whole number of cells apart. A second pass corrects any residue; a new size or data
    /// (`key`) starts again.
    func update(plot: CGRect, grid: GridSnapContext, key: String, xSegments: Int, xUnit: CGFloat?, yRange: ClosedRange<Double>?) {
        guard !paused else { return }
        if measuredFor != key {
            let now = Date()
            restarts = restarts.filter { now.timeIntervalSince($0) < 1 } + [now]
            if restarts.count > GridSnapLayout.maxRestartsPerSecond {
                pause()
                return
            }
            measuredFor = key
            passes = 0
            if plotSize != nil || shift != .zero {
                plotSize = nil
                shift = .zero
                yTicks = nil
                return
            }
        }
        let cell = Double(grid.cell)
        let dx = GridSnap.gridShift(plot.minX - grid.origin.x, cell: cell)
        let dy = GridSnap.gridShift(plot.minY - grid.origin.y, cell: cell)
        if passes == 0 {
            let width = GridSnap.snappedLength(plot.width - dx, cell: cell, segments: xSegments, unit: xUnit.map(Double.init))
            let cells = Int(((plot.height - dy) / cell).rounded(.down))
            var height = GridSnap.snappedLength(plot.height - dy, cell: cell)
            if let yRange {
                // Every tick on a grid line when that costs at most a cell of height; otherwise the plot fills
                // every cell with its edges on lines and round ticks between, as pageGridSnap trades it.
                if let fitted = GridSnap.fittedTicks(yRange.lowerBound, yRange.upperBound, cells: cells),
                   fitted.cellsPerStep * (fitted.ticks.count - 1) >= cells - 1 {
                    yTicks = fitted.ticks
                    height = Double(fitted.cellsPerStep * (fitted.ticks.count - 1)) * cell
                } else {
                    yTicks = GridSnap.niceTicks(yRange.lowerBound, yRange.upperBound, maxCount: ExpandedChartWeb.tickCount)
                }
            }
            shift = CGSize(width: dx, height: dy)
            plotSize = CGSize(width: width, height: height)
            passes = 1
        } else if passes < 2, dx > 0 || dy > 0 {
            shift = CGSize(width: shift.width + dx, height: shift.height + dy)
            passes = 2
        }
    }
}

extension View {
    /// Puts a Swift Chart's plot on the page grid when it's in an ExpandedChartFrame (pageGridSnap): the
    /// chart moves onto the next grid lines, its plot takes `layout.plotSize` (which the chart applies in
    /// its `chartPlotStyle`), and `layout.yTicks` fill its height over `yRange`. `xSegments` are the steps
    /// between x ticks, so each lands on a line.
    func gridSnapped(_ layout: GridSnapLayout, key: String, xSegments: Int, xUnit: CGFloat? = nil,
                     yRange: ClosedRange<Double>? = nil) -> some View {
        modifier(GridSnapped(layout: layout, key: key, xSegments: xSegments, xUnit: xUnit, yRange: yRange))
    }
}

private struct PlotMeasure: Equatable {
    let rect: CGRect?
    let remeasure: Int
}

private struct GridSnapped: ViewModifier {
    let layout: GridSnapLayout
    let key: String
    let xSegments: Int
    let xUnit: CGFloat?
    let yRange: ClosedRange<Double>?
    @Environment(\.gridSnap) private var grid
    @State private var space: CGSize = .zero

    func body(content: Content) -> some View {
        if let grid {
            // The space measured is what the chart is offered (a clear view taking all of it), never what the
            // chart grows to, so snapping the plot can't change the space it was snapped for.
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topLeading) { snapped(content, grid: grid) }
                .onGeometryChange(for: CGSize.self, of: { $0.size }) { space = $0 }
        } else {
            content
        }
    }

    private func snapped(_ content: Content, grid: GridSnapContext) -> some View {
        content
            // Measured behind the plot, leaving chartOverlay to touch (chartScrubbing).
            .chartBackground { proxy in
                GeometryReader { geometry in
                    let plot = proxy.plotFrame.map { geometry[$0] }
                        .map { $0.offsetBy(dx: geometry.frame(in: .global).minX, dy: geometry.frame(in: .global).minY) }
                    Color.clear
                        .onChange(of: PlotMeasure(rect: plot, remeasure: layout.remeasure), initial: true) { _, measure in
                            guard let rect = measure.rect else { return }
                            layout.update(plot: rect, grid: grid, key: "\(key):\(Int(space.width))x\(Int(space.height)):\(grid.cell)",
                                          xSegments: xSegments, xUnit: xUnit, yRange: yRange)
                        }
                }
            }
            .padding(.leading, layout.shift.width)
            .padding(.top, layout.shift.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

extension View {
    /// A Swift Chart drawn on the page grid in an ExpandedChartFrame: round y ticks bounding `values`, the
    /// plot snapped onto the grid (`gridSnapped`), hairline axes, and no gridlines of its own; the page's
    /// grid is the gridline. Put it straight after `Chart { … }`, so it wins over the chart's own scales.
    /// Anywhere else the chart is unchanged.
    func gridChart(_ layout: GridSnapLayout, key: String, values: [Double], xSegments: Int = 0) -> some View {
        modifier(GridChart(layout: layout, key: key, values: values, xSegments: xSegments))
    }
}

private struct GridChart: ViewModifier {
    let layout: GridSnapLayout
    let key: String
    let values: [Double]
    let xSegments: Int
    @Environment(\.gridSnap) private var grid

    func body(content: Content) -> some View {
        if grid != nil, let low = values.min(), let high = values.max() {
            let ticks = layout.yTicks ?? GridSnap.niceTicks(low, high, maxCount: ExpandedChartWeb.tickCount)
            content
                .chartYScale(domain: ticks.first!...ticks.last!)
                .chartYAxis {
                    AxisMarks(position: .leading, values: ticks) { value in
                        AxisValueLabel {
                            FGText(value.as(Double.self).map(ProgressAggregations.format) ?? "", size: .xxs, tone: .muted)
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks { _ in AxisValueLabel().foregroundStyle(Palette.textMuted) }
                }
                .chartPlotStyle { plot in
                    plot.frame(width: layout.plotSize?.width, height: layout.plotSize?.height)
                        .overlay(alignment: .leading) { Rectangle().fill(Palette.textMuted.opacity(SidePaneWeb.axisOpacity)).frame(width: SidePaneWeb.hairline) }
                        .overlay(alignment: .bottom) {
                            // On the grid line under the plot, as the leading one is on the line at its edge.
                            Rectangle().fill(Palette.textMuted.opacity(SidePaneWeb.axisOpacity)).frame(height: SidePaneWeb.hairline).offset(y: SidePaneWeb.hairline)
                        }
                }
                .gridSnapped(layout, key: key, xSegments: xSegments, yRange: low...high)
        } else {
            content
        }
    }
}

enum ExpandedChartWeb {
    /// How long the size must hold still before the chart is built: a phone's turn to landscape animates.
    static let stableMilliseconds = 200
    static let settleMilliseconds = 150 // web: client/src/components/analytics/ExpandedChartFrame.jsx (shown on the frame after mounting)
    static let fade: Double = 0.2 // web: client/src/components/analytics/ExpandedChartFrame.module.css .expanded, .chart transitions
    static let tickCount = 6 // web: client/src/components/analytics/chartDensityOptions.js (expanded: Chart.js's own tick count)
}


