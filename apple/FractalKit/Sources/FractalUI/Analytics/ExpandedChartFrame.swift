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
            chart
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .environment(\.gridSnap, GridSnapContext(cell: cell, origin: gridOrigin))
                .onPreferenceChange(ExpandedChartDetailKey.self) { detail = $0 }
                // Drawn while hidden, so it has settled on the grid by the time it fades in.
                .opacity(chartShown ? 1 : 0)
        }
        // One grid cell of inset, so the chart sits on the page grid's cells.
        .padding(cell)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
        .task(id: Self.isReady(size)) {
            guard Self.isReady(size), !shown else { return }
            // A moment for the plot's grid passes, then two fades as on the web: the frame, then the chart.
            try? await Task.sleep(for: .milliseconds(ExpandedChartWeb.settleMilliseconds))
            withAnimation(.easeInOut(duration: ExpandedChartWeb.fade)) { shown = true }
            withAnimation(.easeInOut(duration: ExpandedChartWeb.fade).delay(ExpandedChartWeb.fade)) { chartShown = true }
        }
        #if os(iOS)
        .onAppear { OrientationLock.allowLandscape() }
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

/// Where a snapped chart puts its plot: how far it moves the chart onto the grid's lines and the plot's
/// size in whole cells. A chart owns one (`@State`) and sizes its plot from it in `chartPlotStyle`.
@MainActor @Observable
final class GridSnapLayout {
    /// The plot's size, nil until measured (the chart then lays out as it likes).
    private(set) var plotSize: CGSize?
    private(set) var shift: CGSize = .zero
    private var measuredFor: String?
    private var passes = 0

    /// pageGridSnap's passes: measure the plot as laid out, move it onto the next grid lines, and take the
    /// longest length whose `segments` each span whole cells. A second pass corrects any residue; a new
    /// size or data (`key`) starts again.
    func update(plot: CGRect, grid: GridSnapContext, key: String, segments: (x: Int, y: Int), xUnit: CGFloat?) {
        if measuredFor != key {
            measuredFor = key
            passes = 0
            if plotSize != nil || shift != .zero {
                plotSize = nil
                shift = .zero
                return
            }
        }
        let cell = Double(grid.cell)
        let dx = GridSnap.gridShift(plot.minX - grid.origin.x, cell: cell)
        let dy = GridSnap.gridShift(plot.minY - grid.origin.y, cell: cell)
        if passes == 0 {
            let width = GridSnap.snappedLength(plot.width - dx, cell: cell, segments: segments.x, unit: xUnit.map(Double.init))
            let height = GridSnap.snappedLength(plot.height - dy, cell: cell, segments: segments.y)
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
    /// chart moves onto the next grid lines and its plot takes `layout.plotSize`, which the chart applies
    /// in its `chartPlotStyle`. `segments` are the steps between ticks on each axis, so each lands on a line.
    func gridSnapped(_ layout: GridSnapLayout, key: String, segments: (x: Int, y: Int), xUnit: CGFloat? = nil) -> some View {
        modifier(GridSnapped(layout: layout, key: key, segments: segments, xUnit: xUnit))
    }
}

private struct GridSnapped: ViewModifier {
    let layout: GridSnapLayout
    let key: String
    let segments: (x: Int, y: Int)
    let xUnit: CGFloat?
    @Environment(\.gridSnap) private var grid
    @State private var space: CGSize = .zero

    func body(content: Content) -> some View {
        if let grid {
            content
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        let plot = proxy.plotFrame.map { geometry[$0] }
                            .map { $0.offsetBy(dx: geometry.frame(in: .global).minX, dy: geometry.frame(in: .global).minY) }
                        Color.clear
                            .onChange(of: plot, initial: true) { _, rect in
                                guard let rect else { return }
                                layout.update(plot: rect, grid: grid, key: "\(key):\(Int(space.width))x\(Int(space.height)):\(grid.cell)",
                                              segments: segments, xUnit: xUnit)
                            }
                    }
                    .allowsHitTesting(false)
                }
                .padding(.leading, layout.shift.width)
                .padding(.top, layout.shift.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .onGeometryChange(for: CGSize.self, of: { $0.size }) { space = $0 }
        } else {
            content
        }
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
            let ticks = GridSnap.niceTicks(low, high, maxCount: ExpandedChartWeb.tickCount)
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
                .gridSnapped(layout, key: "\(key):\(ticks.count)", segments: (x: xSegments, y: ticks.count - 1))
        } else {
            content
        }
    }
}

enum ExpandedChartWeb {
    static let settleMilliseconds = 150 // web: client/src/components/analytics/ExpandedChartFrame.jsx (shown on the frame after mounting)
    static let fade: Double = 0.2 // web: client/src/components/analytics/ExpandedChartFrame.module.css .expanded, .chart transitions
    static let tickCount = 6 // web: client/src/components/analytics/chartDensityOptions.js (expanded: Chart.js's own tick count)
}

