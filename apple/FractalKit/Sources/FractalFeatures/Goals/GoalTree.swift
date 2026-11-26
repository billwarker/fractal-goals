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
        public var isSmart: Bool { goal["is_smart"]?.bool ?? false }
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
        public init(hideCompletedGoals: Bool = false) { self.hideCompletedGoals = hideCompletedGoals }
    }

    public init(rootId: String, goals: [JSONValue], levels: GoalLevels, settings: Settings = .init()) {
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
            if settings.hideCompletedGoals && (goal["completed"]?.bool ?? false) { return }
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

        public static func position(_ node: Node) -> (x: Double, y: Double) {
            (origin.x + Double(node.depth) * indent, origin.y + Double(node.row) * rowHeight)
        }
    }
}
