import Charts
import FractalDesign
import SwiftUI

/// Chart.js's tooltip (ChartJSWrapper.jsx `plugins.tooltip`): a title, usually the date, over the values,
/// on the tooltip's background with the border colour.
struct ChartTooltip: View {
    let title: String
    let lines: [String]

    /// A point's date as the tooltip titles it (Chart.js's time scale `tooltipFormat: 'MMM d, yyyy'`).
    static func title(_ date: Date?, timeZone: TimeZone = .current) -> String {
        guard let date else { return "" }
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = "MMM d, yyyy"
        return formatter.string(from: date)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
            if !title.isEmpty { FGText(title, size: .xs, weight: .bold) }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                FGText(line, size: .xs, tone: .secondary)
            }
        }
        .fixedSize()
        .padding(ChartTooltipWeb.padding)
        .background(ThemeColor("color-bg-tooltip"), in: RoundedRectangle(cornerRadius: ChartTooltipWeb.radius))
        .overlay(RoundedRectangle(cornerRadius: ChartTooltipWeb.radius).strokeBorder(Palette.border, lineWidth: SidePaneWeb.hairline))
    }
}

enum ChartTooltipWeb {
    static let padding: CGFloat = 12 // web: client/src/components/analytics/ChartJSWrapper.jsx tooltip padding
    static let radius: CGFloat = 6 // web: client/src/components/analytics/ChartJSWrapper.jsx tooltip cornerRadius
}

extension View {
    /// Touch for a chart's tooltip, as hovering does on the web: a tap picks the nearest point, and a finger
    /// dragged across the chart moves through them, with a tick of haptic feedback each time. `position`
    /// gives point `i`'s place in the plot (ChartProxy.position); `alongX` picks by x alone (a line over
    /// time), otherwise by distance (a scatter). Off when `enabled` is false, leaving taps to the chart's
    /// container (a compact chart expands).
    func chartScrubbing(_ selection: Binding<Int?>, count: Int, alongX: Bool, enabled: Bool = true,
                        position: @escaping (ChartProxy, Int) -> CGPoint?) -> some View {
        modifier(ChartScrubbing(selection: selection, count: count, alongX: alongX, enabled: enabled, position: position))
    }
}

private struct ChartScrubbing: ViewModifier {
    @Binding var selection: Int?
    let count: Int
    let alongX: Bool
    let enabled: Bool
    let position: (ChartProxy, Int) -> CGPoint?

    func body(content: Content) -> some View {
        if enabled {
            content
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                                guard let plot = proxy.plotFrame.map({ geometry[$0] }) else { return }
                                let touch = CGPoint(x: drag.location.x - plot.minX, y: drag.location.y - plot.minY)
                                select(nearest(to: touch, proxy: proxy))
                            })
                    }
                }
                .onChange(of: selection) { _, new in
                    if new != nil { Haptics.tick() }
                }
        } else {
            content
        }
    }

    private func nearest(to touch: CGPoint, proxy: ChartProxy) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for index in 0..<count {
            guard let point = position(proxy, index) else { continue }
            let distance = alongX ? abs(point.x - touch.x) : hypot(point.x - touch.x, point.y - touch.y)
            if best == nil || distance < best!.distance { best = (index, distance) }
        }
        return best?.index
    }

    private func select(_ index: Int?) {
        guard index != selection else { return }
        selection = index
    }
}
