import FractalDesign
import FractalFeatures
import SwiftUI

/// FlowTreeEdgeStats.jsx (.flowtree-edge-stats in FlowTree.css): an edge's details, the child's activity time,
/// its share of its siblings' and its last activity, in the web's lines (GoalTimeStats.lines).
/// @web flowTree/FlowTreeEdgeStats
struct FlowTreeEdgeStatsCard: View {
    let lines: GoalTimeStats.Lines

    var body: some View {
        VStack(alignment: .leading, spacing: .zero) {
            FGText(lines.title, size: .xs, tone: .primary, weight: .semibold)
            FGText(lines.time, size: .xs, tone: .secondary)
            FGText(lines.share, size: .xs, tone: .secondary)
            FGText(lines.last, size: .xs, tone: .muted)
        }
        .padding(.vertical, Metric.spacing("sm"))
        .padding(.horizontal, Metric.spacing("md"))
        .background(ThemeColor("color-bg-elevated"), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(lines.title) activity time")
        .accessibilityValue([lines.time, lines.share, lines.last].joined(separator: ", "))
    }
}

/// flowTreeEdges.jsx's ShareLabel (.flowtree-edge-share in FlowTree.css): a point on each edge with the child's
/// share beside it, at the middle of a tree line or, in the hierarchy, where the branch leaves the parent's
/// trunk (the number above the branch). Tapping the point opens the edge details; the edges themselves take no
/// taps. Placed in the canvas's layout points, so it scales with the zoom as React Flow's labels do.
/// @web flowTree/flowTreeEdges
struct EdgeShareLabels: View {
    let hits: [GoalTree.EdgeHit]
    let model: GoalsModel
    let select: (GoalTree.EdgeHit) -> Void
    @Environment(\.colorScheme) private var scheme

    static let point: CGFloat = 8 // web: client/src/FlowTree.css .flowtree-edge-share-point
    /// The number's gap from the dot's centre, and its height above the dot's centre.
    static let valueGap: CGFloat = 6 // web: client/src/FlowTree.css .flowtree-edge-share--right
    static let valueLift: CGFloat = 2 // web: client/src/FlowTree.css .flowtree-edge-share-value

    var body: some View {
        let dark = scheme == .dark
        ZStack(alignment: .topLeading) {
            ForEach(hits, id: \.id) { hit in
                if let share = model.timeShares[hit.id], GoalTimeStats.showsShareLabel(share) {
                    let text = GoalTimeStats.formatShare(share.share)
                    // The edge's colour: the active branch's blue where both ends are on it.
                    let onBranch = model.activeLineage.contains(hit.childId) && model.activeLineage.contains(hit.parentId)
                    let color = ThemeColor(onBranch ? "color-active-branch-line" : "color-connection-line").color(dark: dark)
                    Circle()
                        .fill(color)
                        .frame(width: Self.point, height: Self.point)
                        .overlay(alignment: hit.numberOnLeft ? .trailing : .leading) {
                            // Above the dot, on the side the line leaves clear.
                            FGText(text, size: .xxs, tone: .secondary, weight: .semibold)
                                .monospacedDigit()
                                .fixedSize()
                                .alignmentGuide(hit.numberOnLeft ? .trailing : .leading) { dimensions in
                                    let offset = Self.valueGap + Self.point / 2
                                    return hit.numberOnLeft ? dimensions.width + offset : -offset
                                }
                                .alignmentGuide(VerticalAlignment.center) { dimensions in dimensions.height + Self.valueLift }
                        }
                        // The tap area and the button belong to the dot, so they come before `.position`, which makes
                        // a view fill its parent (after it, every tap on the canvas would open these details).
                        .touchArea(Metric.spacing("md")) { select(hit) }
                        .accessibilityElement()
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel("Time split for \(model.goalName(hit.childId)): \(text) of \(model.goalName(hit.parentId))'s activity time")
                        .accessibilityAction { select(hit) }
                        .position(hit.label)
                }
            }
        }
    }
}

/// An edge whose details are open, and where on screen to anchor them.
struct SelectedEdge: Equatable {
    let hit: GoalTree.EdgeHit
    let anchor: CGPoint
}

/// FlowTree.jsx's edge details on a goal canvas: tapping an edge's share point opens them anchored at the point,
/// as the web's tap card does on phones; a tap anywhere else closes them.
struct GoalCanvasEdgeDetails: ViewModifier {
    let model: GoalsModel
    @Binding var selected: SelectedEdge?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topLeading) {
                Color.clear
                    .frame(width: .zero, height: .zero)
                    .fgDropdown(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
                                hug: true, align: .center) {
                        if let selected, let share = model.timeShares[selected.hit.id] {
                            FlowTreeEdgeStatsCard(lines: GoalTimeStats.lines(
                                childName: model.goalName(selected.hit.childId), parentName: model.goalName(selected.hit.parentId),
                                seconds: share.seconds, share: share.share, lastActivityAt: share.lastActivityAt,
                                windowDays: model.timeWindowDays))
                        }
                    }
                    // After the dropdown: `.position` makes a view fill its parent, which would be its anchor.
                    .position(selected?.anchor ?? .zero)
                    .allowsHitTesting(false)
            }
    }
}

extension GoalTree.EdgeHit {
    /// The label's point on screen through the canvas camera.
    func screenLabel(_ camera: HierarchyCanvas.Camera) -> CGPoint {
        CGPoint(x: camera.offset.x + label.x * camera.zoom, y: camera.offset.y + label.y * camera.zoom)
    }
}
