import FractalAPI
import FractalDomain
import FractalSync
import Foundation

/// A fractal's goals as the Goals page draws them (components/flowTree/flowTreeGraphUtils.js
/// `convertTreeToFlow`): children in the server's order (sort order, then created, then id), then by the
/// level's `sort_children_by`, with sequenced siblings together in step order; completed goals hidden
/// when the view says so.
public struct GoalTree: Sendable {
    public struct Node: Sendable, Identifiable, Equatable {
        public let id: String
        public let parentId: String?
        public let goal: JSONValue
        public let depth: Int
        /// Its place top to bottom, for the hierarchy layout.
        public let row: Int

        public var name: String { goal["name"]?.string ?? "" }
        public var type: String? { goal["type"]?.string }
        public var completed: Bool { goal["completed"]?.bool ?? false }
        public var completedAt: String? { goal["completed_at"]?.string }
        public var isSmart: Bool { SmartGoals.isSmart(goal) }
        public var paused: Bool { goal["paused"]?.bool ?? false }
        public var deadline: String? { goal["deadline"]?.string }
        public var createdAt: String? { goal["attributes"]?["created_at"]?.string ?? goal["created_at"]?.string }
        public var sequencePosition: Int? {
            goal["sequence_track_id"]?.string == nil ? nil : goal["sequence_position"]?.number.map { Int($0) }
        }
    }

    public struct Edge: Sendable, Equatable, Identifiable {
        public let parentId: String
        public let childId: String
        public let completed: Bool
        public var id: String { "\(parentId)-\(childId)" }
    }

    public let nodes: [Node]
    public let edges: [Edge]

    public struct Settings: Sendable, Equatable {
        public var hideCompletedGoals = false
        public var hideInactiveGoals = false
        public var fadeInactiveBranches = false

        public init(hideCompletedGoals: Bool = false, hideInactiveGoals: Bool = false, fadeInactiveBranches: Bool = false) {
            self.hideCompletedGoals = hideCompletedGoals
            self.hideInactiveGoals = hideInactiveGoals
            self.fadeInactiveBranches = fadeInactiveBranches
        }
    }

    public init(rootId: String, goals: [JSONValue], levels: GoalLevels, settings: Settings = .init(),
                activeLineage: Set<String>? = nil, scopedGoalIds: Set<String>? = nil) {
        let parent = { (goal: JSONValue) in goal["attributes"]?["parent_id"]?.string }
        var children: [String: [JSONValue]] = [:]
        var byId: [String: JSONValue] = [:]
        for goal in goals {
            guard let id = goal["id"]?.string else { continue }
            byId[id] = goal
            if let parentId = parent(goal) { children[parentId, default: []].append(goal) }
        }
        let serverOrder = { (left: JSONValue, right: JSONValue) -> Bool in
            let key = { (goal: JSONValue) in
                (goal["attributes"]?["sort_order"]?.number ?? 0,
                 goal["attributes"]?["created_at"]?.string ?? "", goal["id"]?.string ?? "")
            }
            return key(left) < key(right)
        }
        var nodes: [Node] = []
        var edges: [Edge] = []
        var seen = Set<String>()
        func visit(_ goal: JSONValue, depth: Int) {
            guard let id = goal["id"]?.string, seen.insert(id).inserted else { return }
            if id != rootId {
                if settings.hideCompletedGoals && (goal["completed"]?.bool ?? false) { return }
                if settings.hideInactiveGoals, let activeLineage, !activeLineage.contains(id) { return }
                if let scopedGoalIds, !scopedGoalIds.contains(id) { return }
            }
            if let parentId = parent(goal) {
                edges.append(Edge(parentId: parentId, childId: id, completed: goal["completed"]?.bool ?? false))
            }
            nodes.append(Node(id: id, parentId: parent(goal), goal: goal, depth: depth, row: nodes.count))
            let sortBy = levels.level(for: goal)?["sort_children_by"]?.string
            let ordered = Self.orderSequenced(Self.sort((children[id] ?? []).sorted(by: serverOrder), by: sortBy))
            ordered.forEach { visit($0, depth: depth + 1) }
        }
        if let root = byId[rootId] { visit(root, depth: 0) }
        self.nodes = nodes
        self.edges = edges
    }

    /// flowTreeTreeUtils.js `sortChildren`: a stable sort by the level's choice.
    static func sort(_ children: [JSONValue], by sortBy: String?) -> [JSONValue] {
        let date = { (goal: JSONValue, key: String) in goal["attributes"]?[key]?.string ?? goal[key]?.string }
        let byDate = { (key: String) -> [JSONValue] in
            children.enumerated().sorted { left, right in
                switch (date(left.element, key), date(right.element, key)) {
                case (nil, nil): return left.offset < right.offset
                case (nil, _): return false
                case (_, nil): return true
                case (let a?, let b?): return a == b ? left.offset < right.offset : a < b
                }
            }.map(\.element)
        }
        switch sortBy {
        case "deadline": return byDate("deadline")
        case "created_at": return byDate("created_at")
        case "completion_rate":
            return children.enumerated().sorted { left, right in
                let done = { (goal: JSONValue) in (goal["completed"]?.bool ?? false) ? 1 : 0 }
                if done(left.element) != done(right.element) { return done(left.element) > done(right.element) }
                guard let a = date(left.element, "created_at"), let b = date(right.element, "created_at"), a != b else {
                    return left.offset < right.offset
                }
                return a < b
            }.map(\.element)
        default: return children
        }
    }

    /// goalSequenceOrder.js: siblings in a sequence sit together, in step order, where the track's first
    /// member would sort; other siblings keep their places.
    static func orderSequenced(_ children: [JSONValue]) -> [JSONValue] {
        let track = { (goal: JSONValue) in goal["sequence_track_id"]?.string }
        var tracks: [String: [JSONValue]] = [:]
        for child in children { if let id = track(child) { tracks[id, default: []].append(child) } }
        if tracks.isEmpty { return children }
        var placed = Set<String>()
        return children.flatMap { child -> [JSONValue] in
            guard let id = track(child) else { return [child] }
            guard placed.insert(id).inserted else { return [] }
            return tracks[id]!.enumerated().sorted { left, right in
                let position = { (goal: JSONValue) in goal["sequence_position"]?.number ?? 0 }
                return position(left.element) == position(right.element)
                    ? left.offset < right.offset : position(left.element) < position(right.element)
            }.map(\.element)
        }
    }

    /// flowTreeLayout.js `getHierarchyLayoutedElements` at phone size: 28 pt per level, 84 pt per row.
    public enum HierarchyLayout {
        public static let indent: Double = 28
        public static let rowHeight: Double = 84
        public static let origin = (x: 24.0, y: 32.0)
        public static let iconSize: Double = 22
        /// FlowTree.module.css `.nodeContainerHierarchy` pads the icon 4 pt down.
        public static let iconTop: Double = 4

        public static func position(_ node: Node) -> (x: Double, y: Double) {
            (origin.x + Double(node.depth) * indent, origin.y + Double(node.row) * rowHeight)
        }

        /// Where a connector meets a node: React Flow's left handle, 4 pt left of the icon at its middle.
        public static func handle(_ node: Node) -> (x: Double, y: Double) {
            let at = position(node)
            return (at.x - 4, at.y + iconTop + iconSize / 2)
        }

        /// How far left of the handles a `step` edge turns down.
        public static let stepOffset: Double = 20

        /// A React Flow `step` edge between two left handles: out 20 pt, down, then across.
        public static func connector(from parent: Node, to child: Node) -> [(x: Double, y: Double)] {
            let from = handle(parent), to = handle(child)
            let elbow = min(from.x, to.x) - stepOffset
            return [from, (elbow, from.y), (elbow, to.y), to]
        }
    }

    /// flowTreeGraphUtils.js: an edge is drawn plain; in the completion colour when its goal is complete;
    /// or, on an active branch (both ends active), in the active-branch colour (the completion colour when
    /// both ends are complete), thicker.
    public enum EdgeStyle: Equatable, Sendable {
        case plain
        case completed
        case active(completedColor: Bool, completedEdge: Bool)

        public var width: Double {
            switch self {
            case .plain: 1.5
            case .completed: 2.5
            case .active(_, let completedEdge): completedEdge ? 3 : 2.25
            }
        }
    }

    public func style(_ edge: Edge, activeLineage: Set<String>) -> EdgeStyle {
        style(edge, activeLineage: activeLineage, parentCompleted: nodes.first { $0.id == edge.parentId }?.completed ?? false)
    }

    func style(_ edge: Edge, activeLineage: Set<String>, parentCompleted: Bool) -> EdgeStyle {
        guard activeLineage.contains(edge.parentId), activeLineage.contains(edge.childId) else {
            return edge.completed ? .completed : .plain
        }
        return .active(completedColor: parentCompleted && edge.completed, completedEdge: edge.completed)
    }

    /// useFlowTreeMetrics.js `getActiveLineageIds`: each goal with recent evidence and its ancestors,
    /// stopping at a paused goal.
    public func activeLineage(evidence: Set<String>) -> Set<String> {
        let byId = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        var active = Set<String>()
        for goalId in evidence {
            var current: String? = goalId
            while let id = current {
                if byId[id]?.paused == true { break }
                active.insert(id)
                current = byId[id]?.parentId
            }
        }
        return active
    }

    /// flowTreeGraphUtils.js: "+ Add <child type>" names the one level a goal can have beneath it, else
    /// "Child Goal" (goalHelpers.js `getValidChildTypes`: any lower level). None for the lowest level.
    public static func childTypeName(for type: String?) -> String? {
        let ranks = ["UltimateGoal", "LongTermGoal", "MidTermGoal", "ShortTermGoal", "ImmediateGoal"]
        guard let type, let rank = ranks.firstIndex(of: type) else { return nil }
        let below = ranks[(rank + 1)...]
        guard let only = below.first else { return nil }
        guard below.count == 1 else { return "Child Goal" }
        return only.replacingOccurrences(of: "([A-Z])", with: " $1", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}

extension GoalTree {
    /// Tree mode's positions (getLayoutedElements): each goal's icon corner, nodes and edges in tree order.
    public func treePositions(_ dimensions: TreeLayout.Dimensions) -> [String: CGPoint] {
        TreeLayout.positions(nodes: nodes.map(\.id), edges: edges.map { ($0.parentId, $0.childId) }, dimensions: dimensions)
    }
}
