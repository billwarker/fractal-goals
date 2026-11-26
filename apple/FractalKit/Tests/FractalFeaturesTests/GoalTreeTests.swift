import FractalAPI
import Testing
@testable import FractalFeatures

@Suite("The Goals page's tree, as the flow tree orders it")
struct GoalTreeTests {
    func goal(_ id: String, parent: String?, order: Int = 0, created: String = "2026-01-01", type: String = "MidTermGoal",
              completed: Bool = false, deadline: String? = nil, track: String? = nil, step: Int? = nil) -> JSONValue {
        ["id": .string(id), "name": .string(id), "type": .string(type), "completed": .bool(completed),
         "deadline": deadline.map(JSONValue.string) ?? .null,
         "sequence_track_id": track.map(JSONValue.string) ?? .null,
         "sequence_position": step.map { .number(Double($0)) } ?? .null,
         "attributes": ["parent_id": parent.map(JSONValue.string) ?? .null, "sort_order": .number(Double(order)),
                        "created_at": .string(created)]]
    }

    @Test func childrenFollowTheServersOrderThenSequences() {
        let goals = [
            goal("r", parent: nil, type: "UltimateGoal"),
            goal("c", parent: "r", order: 2), goal("a", parent: "r", order: 1),
            goal("s2", parent: "r", order: 0, created: "2026-01-02", track: "t", step: 2),
            goal("s1", parent: "r", order: 3, track: "t", step: 1),
            goal("a1", parent: "a", order: 0),
        ]
        let tree = GoalTree(rootId: "r", goals: goals, levels: GoalLevels(levels: []))
        #expect(tree.nodes.map(\.id) == ["r", "s1", "s2", "a", "a1", "c"])
        #expect(tree.nodes.map(\.depth) == [0, 1, 1, 1, 2, 1])
        #expect(tree.nodes.map(\.row) == Array(0..<6))
        #expect(tree.edges.count == 5)
    }

    @Test func aLevelCanSortItsChildrenByDueDate() {
        let goals = [
            goal("r", parent: nil, type: "UltimateGoal"),
            goal("late", parent: "r", order: 0, deadline: "2026-06-01"), goal("none", parent: "r", order: 1),
            goal("soon", parent: "r", order: 2, deadline: "2026-02-01"),
        ]
        let levels = GoalLevels(levels: [["name": "Ultimate Goal", "sort_children_by": "deadline"]])
        #expect(GoalTree(rootId: "r", goals: goals, levels: levels).nodes.map(\.id) == ["r", "soon", "late", "none"])
    }

    @Test func completedGoalsHideWithTheirBranches() {
        let goals = [goal("r", parent: nil), goal("done", parent: "r", completed: true), goal("under", parent: "done"),
                     goal("open", parent: "r")]
        let tree = GoalTree(rootId: "r", goals: goals, levels: GoalLevels(levels: []), settings: .init(hideCompletedGoals: true))
        #expect(tree.nodes.map(\.id) == ["r", "open"])
    }

    @Test func theLevelsAFractalSeesLayerAsTheServersDo() {
        let system: [JSONValue] = [["id": "s1", "name": "Ultimate Goal", "color": "#111111"],
                                   ["id": "s2", "name": "Mid Term Goal", "color": "#222222"]]
        let own: [JSONValue] = [["id": "u1", "name": "Mid Term Goal", "color": "#333333", "root_id": nil],
                                ["id": "f1", "name": "Mid Term Goal", "color": "#444444", "root_id": "r"],
                                ["id": "f2", "name": "Mid Term Goal", "color": "#555555", "root_id": "other"]]
        let effective = GoalLevels.effective(system: system, own: own, rootId: "r")
        #expect(effective.map { $0["id"]?.string } == ["s1", "f1"])
        let levels = GoalLevels(levels: effective)
        #expect(levels.storedColor(["type": "MidTermGoal"]) == "#444444")
        #expect(levels.icon(["type": "ShortTermGoal"]) == "triangle")
    }
}

private extension GoalLevels {
    func icon(_ goal: JSONValue) -> String { icon(for: goal) }
}
