import FractalAPI
import FractalSync
import Foundation
import Testing
@testable import FractalFeatures

@Suite("The Goals page's tree, as the flow tree orders it")
struct GoalTreeTests {
    func goal(_ id: String, parent: String?, order: Int = 0, created: String = "2026-01-01", type: String = "MidTermGoal",
              completed: Bool = false, deadline: String? = nil, track: String? = nil, step: Int? = nil,
              paused: Bool = false) -> JSONValue {
        ["id": .string(id), "name": .string(id), "type": .string(type), "completed": .bool(completed), "paused": .bool(paused),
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

    @Test func inactiveGoalsAndProgramScopeFilterTheTree() {
        let goals = [goal("r", parent: nil), goal("a", parent: "r"), goal("a1", parent: "a"), goal("b", parent: "r")]
        let activeOnly = GoalTree(rootId: "r", goals: goals, levels: GoalLevels(levels: []),
                                  settings: .init(hideInactiveGoals: true), activeLineage: ["r", "a", "a1"])
        #expect(activeOnly.nodes.map(\.id) == ["r", "a", "a1"])
        let scoped = GoalTree(rootId: "r", goals: goals, levels: GoalLevels(levels: []),
                              scopedGoalIds: ["r", "b"])
        #expect(scoped.nodes.map(\.id) == ["r", "b"])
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
    /// The web's own paths for the showcase (React Flow `step` edges between left handles), read from the
    /// page: root at (24, 32) to its first child at (52, 116) runs (20, 47) → (0, 47) → (0, 131) → (48, 131).
    @Test func connectorsRunAsTheWebsStepEdges() {
        let tree = GoalTree(rootId: "r", goals: [goal("r", parent: nil, type: "UltimateGoal"), goal("a", parent: "r")],
                            levels: GoalLevels(levels: []))
        let points = GoalTree.HierarchyLayout.connector(from: tree.nodes[0], to: tree.nodes[1])
        #expect(points.map { [$0.x, $0.y] } == [[20, 47], [0, 47], [0, 131], [48, 131]])
    }

    @Test func practiceLightsAGoalsLineUpToThePausedGoalAbove() {
        let goals = [
            goal("r", parent: nil, type: "UltimateGoal"), goal("p", parent: "r", paused: true),
            goal("a", parent: "p"), goal("b", parent: "r"), goal("b1", parent: "b"),
        ]
        let tree = GoalTree(rootId: "r", goals: goals, levels: GoalLevels(levels: []))
        #expect(tree.activeLineage(evidence: ["a", "b1"]) == ["a", "b1", "b", "r"])
    }

    @Test func edgesTakeTheWebsColours() {
        let goals = [
            goal("r", parent: nil, type: "UltimateGoal"), goal("a", parent: "r"), goal("done", parent: "r", completed: true),
            goal("d", parent: "done", completed: true), goal("plain", parent: "r"),
        ]
        let tree = GoalTree(rootId: "r", goals: goals, levels: GoalLevels(levels: []))
        let lineage = tree.activeLineage(evidence: ["a", "d"])
        let style = { (child: String) in tree.style(tree.edges.first { $0.childId == child }!, activeLineage: lineage) }
        #expect(style("a") == .active(completedColor: false, completedEdge: false))
        #expect(style("done") == .active(completedColor: false, completedEdge: true))
        #expect(style("d") == .active(completedColor: true, completedEdge: true))
        #expect(style("plain") == .plain)
        #expect(GoalTree.EdgeStyle.active(completedColor: true, completedEdge: true).width == 3)
    }

    @Test func addChildNamesTheOnlyLevelBelowElseChildGoal() {
        #expect(GoalTree.childTypeName(for: "UltimateGoal") == "Child Goal")
        #expect(GoalTree.childTypeName(for: "ShortTermGoal") == "Immediate Goal")
        #expect(GoalTree.childTypeName(for: "ImmediateGoal") == nil)
    }

    @MainActor
    @Test func viewSettingsPersistAcrossAppRestarts() {
        let rootId = "test-persist-\(UUID().uuidString)"
        let keys = [
            "goals_view_mode:\(rootId)",
            "goals_hide_completed:\(rootId)",
            "goals_hide_inactive:\(rootId)",
            "goals_fade_inactive:\(rootId)",
            "goals_scoped_program:\(rootId)",
        ]
        defer { for key in keys { UserDefaults.standard.removeObject(forKey: key) } }

        let app = AppModel(configuration: APIConfiguration(baseURL: URL(string: "https://api.test")!, build: 1, deviceName: "iPhone"),
                           credentials: MemoryCredentialStore(), directory: FileManager.default.temporaryDirectory)
        let first = GoalsModel(app: app, rootId: rootId)
        first.mode = .tree
        first.settings.hideCompletedGoals = true
        first.settings.hideInactiveGoals = true
        first.settings.fadeInactiveBranches = true
        first.scopedProgramId = "program-42"

        let restored = GoalsModel(app: app, rootId: rootId)
        #expect(restored.mode == .tree)
        #expect(restored.settings.hideCompletedGoals == true)
        #expect(restored.settings.hideInactiveGoals == true)
        #expect(restored.settings.fadeInactiveBranches == true)
        #expect(restored.scopedProgramId == "program-42")

        restored.scopedProgramId = nil
        let cleared = GoalsModel(app: app, rootId: rootId)
        #expect(cleared.scopedProgramId == nil)
    }
}

private extension GoalLevels {
    func icon(_ goal: JSONValue) -> String { icon(for: goal) }
}
