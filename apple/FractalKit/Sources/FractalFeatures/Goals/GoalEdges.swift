import CoreGraphics
import Foundation

/// The goal tree's connectors, ready to draw: every edge's look as flowTreeGraphUtils.js `convertTreeToFlow`
/// styles it (FlowTree.css for the glows and the journey flow), bucketed into layers of one look each.
///
/// Built once per tree, lineage and setting (GoalsModel caches it), in the layout's own coordinates, so a
/// redraw only maps segments to the screen. Layers draw in order, faded under plain under completed under the
/// active branch, so a thin edge never cuts across a glowing one. Within a layer each segment is stroked once:
/// a hierarchy parent's trunk is one line, however many children hang off it, so shared trunks never stack
/// their glows or alpha.
public struct GoalEdges: Sendable, Equatable {
    public struct Segment: Sendable, Equatable {
        public let from: CGPoint
        public let to: CGPoint

        public init(from: CGPoint, to: CGPoint) {
            self.from = from
            self.to = to
        }
    }

    /// The colour an edge takes; the view resolves it for the theme.
    public enum Ink: Int, Sendable, Hashable, Comparable {
        /// --color-connection-line
        case connection
        /// The user's completed-goal colour.
        case completed
        /// --color-active-branch-line
        case activeBranch

        public static func < (lhs: Ink, rhs: Ink) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// One CSS `drop-shadow(0 0 <radius> <colour at alpha × --flowtree-glow-strength>)`.
    public struct Glow: Sendable, Hashable {
        public let radius: Double
        public let alpha: Double
    }

    public struct Look: Sendable, Hashable {
        public let ink: Ink
        public let width: Double
        public let opacity: Double
        public let glows: [Glow]
        /// `strokeDasharray` (the journey flow), in layout points.
        public let dash: [Double]
        public let tier: Tier
    }

    /// Where a look sits in the stack, bottom first.
    public enum Tier: Int, Sendable, Hashable, Comparable {
        case faded, plain, completed, activeBranch, flow

        public static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public struct Layer: Sendable, Equatable {
        public let look: Look
        public let segments: [Segment]
    }

    /// The edges, bottom layer first.
    public let layers: [Layer]
    /// The journey flow over the active branch (tree layout only), drawn above every layer and animated.
    public let flow: [Layer]
    /// Every segment's extent, in layout points (null when there are none).
    public let bounds: CGRect
    /// Hierarchy segments run only across and down, so the view can snap them to whole pixels.
    public let axisAligned: Bool

    public static let empty = GoalEdges(layers: [], flow: [], bounds: .null, axisAligned: false)

    // MARK: The web's numbers

    /// design-tokens.css `--flowtree-glow-strength`: glows read as light on dark; the light theme draws crisp lines.
    public static func glowStrength(dark: Bool) -> Double { dark ? 1 : 0.25 }

    /// journeyFlowToRoot: the dash pattern travels one period (7 + 15) every 1.25 s, towards the root.
    public static let flowPeriod: Double = 1.25
    /// Fast enough that the dash, at most 18 pt a second at full size, glides; half a ProMotion display's rate.
    public static let flowFrameInterval: Double = 1.0 / 60

    /// .react-flow__edge-path with flowTreeGraphUtils.js's inline styles.
    static let plain = Look(ink: .connection, width: 1.5, opacity: 1, glows: [], dash: [], tier: .plain)
    static let completed = Look(ink: .completed, width: 2.5, opacity: 1, glows: [], dash: [], tier: .completed)
    /// .faded-edge: 1 pt at 0.16 (0.26 when the goal is paused), in the edge's own colour.
    static func faded(ink: Ink, paused: Bool) -> Look {
        Look(ink: ink, width: 1, opacity: paused ? 0.26 : 0.16, glows: [], dash: [], tier: .faded)
    }
    /// .active-branch-edge: 2.25 pt (3 into a completed goal) at 0.88, glowing.
    static func active(ink: Ink, completedEdge: Bool) -> Look {
        Look(ink: ink, width: completedEdge ? 3 : 2.25, opacity: 0.88,
             glows: [Glow(radius: 2, alpha: 0.55), Glow(radius: 7, alpha: 0.24)], dash: [], tier: .activeBranch)
    }
    /// .active-branch-flow-edge: a 2 pt `7 15` dash at 0.58 with its own wider glow.
    static func flow(ink: Ink) -> Look {
        Look(ink: ink, width: 2, opacity: 0.58,
             glows: [Glow(radius: 3, alpha: 0.62), Glow(radius: 8, alpha: 0.28)], dash: [7, 15], tier: .flow)
    }

    /// Where a look sits in the stack: tier, then the thinner line first, then by ink so the order is stable.
    static func drawsBefore(_ lhs: Look, _ rhs: Look) -> Bool {
        if lhs.tier != rhs.tier { return lhs.tier < rhs.tier }
        if lhs.width != rhs.width { return lhs.width < rhs.width }
        if lhs.ink != rhs.ink { return lhs.ink < rhs.ink }
        return lhs.opacity < rhs.opacity
    }
}

extension GoalTree {
    /// How the layout places a goal for its edges.
    public enum EdgeGeometry: Sendable {
        /// React Flow `step` edges between left handles (HierarchyLayout).
        case hierarchy
        /// Straight lines between icon centres; `positions` are each icon's top-left corner (TreeLayout).
        case tree(positions: [String: CGPoint], iconSize: Double)
    }

    /// Each edge's look (flowTreeGraphUtils.js): faded when "Fade inactive branches" is on and the child is off
    /// the active lineage (paused goals stop the lineage, so they fade too); else the active branch when both
    /// ends are on it; else completed or plain.
    func look(_ edge: Edge, activeLineage: Set<String>, fadeInactiveBranches: Bool, completed: Set<String>,
              paused: Set<String>) -> GoalEdges.Look {
        if fadeInactiveBranches && !activeLineage.contains(edge.childId) {
            return GoalEdges.faded(ink: edge.completed ? .completed : .connection, paused: paused.contains(edge.childId))
        }
        switch style(edge, activeLineage: activeLineage, parentCompleted: completed.contains(edge.parentId)) {
        case .plain: return GoalEdges.plain
        case .completed: return GoalEdges.completed
        case .active(let completedColor, let completedEdge):
            return GoalEdges.active(ink: completedColor ? .completed : .activeBranch, completedEdge: completedEdge)
        }
    }

    public func edges(_ geometry: EdgeGeometry, activeLineage: Set<String>, fadeInactiveBranches: Bool) -> GoalEdges {
        let byId = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        let completed = Set(nodes.lazy.filter(\.completed).map(\.id))
        let paused = Set(nodes.lazy.filter(\.paused).map(\.id))

        // Bucket by look, each parent's children together (in tree order) for the hierarchy's trunks.
        struct GroupKey: Hashable { let look: GoalEdges.Look; let parentId: String }
        var groups: [GoalEdges.Look: [(parent: Node, children: [Node])]] = [:]
        var groupIndex: [GroupKey: Int] = [:]
        var flowEdges: [GoalEdges.Ink: [Edge]] = [:]
        for edge in edges {
            guard let parent = byId[edge.parentId], let child = byId[edge.childId] else { continue }
            let look = look(edge, activeLineage: activeLineage, fadeInactiveBranches: fadeInactiveBranches,
                            completed: completed, paused: paused)
            let key = GroupKey(look: look, parentId: parent.id)
            if let index = groupIndex[key] {
                groups[look]![index].children.append(child)
            } else {
                groupIndex[key] = groups[look, default: []].count
                groups[look, default: []].append((parent, [child]))
            }
            if case .tree = geometry, look.tier == .activeBranch { flowEdges[look.ink, default: []].append(edge) }
        }

        var bounds = CGRect.null
        func segment(_ from: CGPoint, _ to: CGPoint) -> GoalEdges.Segment {
            bounds = bounds.union(CGRect(x: min(from.x, to.x), y: min(from.y, to.y),
                                         width: abs(to.x - from.x), height: abs(to.y - from.y)))
            return GoalEdges.Segment(from: from, to: to)
        }

        let layers = groups.keys.sorted(by: GoalEdges.drawsBefore).map { look -> GoalEdges.Layer in
            let parents = groups[look] ?? []
            let segments: [GoalEdges.Segment]
            switch geometry {
            case .hierarchy:
                segments = parents.flatMap { parent, children in Self.hierarchySegments(parent, children, segment) }
            case .tree(let positions, let iconSize):
                segments = parents.flatMap { parent, children in
                    children.compactMap { child in
                        guard let from = positions[parent.id], let to = positions[child.id] else { return nil }
                        return segment(Self.centre(from, iconSize), Self.centre(to, iconSize))
                    }
                }
            }
            return GoalEdges.Layer(look: look, segments: segments)
        }.filter { !$0.segments.isEmpty }

        var flow: [GoalEdges.Layer] = []
        if case .tree(let positions, let iconSize) = geometry {
            flow = flowEdges.keys.sorted().compactMap { ink in
                // Parent to child, as the web's path runs: the dash offset grows, so the dashes run to the root.
                let segments = (flowEdges[ink] ?? []).compactMap { edge -> GoalEdges.Segment? in
                    guard let from = positions[edge.parentId], let to = positions[edge.childId] else { return nil }
                    return GoalEdges.Segment(from: Self.centre(from, iconSize), to: Self.centre(to, iconSize))
                }
                return segments.isEmpty ? nil : GoalEdges.Layer(look: GoalEdges.flow(ink: ink), segments: segments)
            }
        }

        let axisAligned = if case .hierarchy = geometry { true } else { false }
        return GoalEdges(layers: layers, flow: flow, bounds: bounds, axisAligned: axisAligned)
    }

    private static func centre(_ corner: CGPoint, _ iconSize: Double) -> CGPoint {
        CGPoint(x: corner.x + iconSize / 2, y: corner.y + iconSize / 2)
    }

    /// One parent's `step` edges to the children in a layer (HierarchyLayout.connector, merged): the stub out to
    /// the elbow, one trunk down to the lowest child, and a branch across to each child.
    private static func hierarchySegments(_ parent: Node, _ children: [Node],
                                          _ segment: (CGPoint, CGPoint) -> GoalEdges.Segment) -> [GoalEdges.Segment] {
        typealias Layout = HierarchyLayout
        let from = Layout.handle(parent)
        let handles = children.map(Layout.handle)
        let elbow = handles.reduce(from.x) { min($0, $1.x) } - Layout.stepOffset
        let top = handles.reduce(from.y) { min($0, $1.y) }
        let bottom = handles.reduce(from.y) { max($0, $1.y) }
        var segments = [
            segment(CGPoint(x: from.x, y: from.y), CGPoint(x: elbow, y: from.y)),
            segment(CGPoint(x: elbow, y: top), CGPoint(x: elbow, y: bottom)),
        ]
        for to in handles {
            segments.append(segment(CGPoint(x: elbow, y: to.y), CGPoint(x: to.x, y: to.y)))
        }
        return segments
    }
}
