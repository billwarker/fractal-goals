import FractalAPI
import FractalDomain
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

    @Test func hierarchyEdgesShareOneTrunkPerParentAndLayer() {
        let goals = [
            goal("r", parent: nil, type: "UltimateGoal"),
            goal("a", parent: "r", order: 0), goal("a1", parent: "a"),
            goal("b", parent: "r", order: 1), goal("c", parent: "r", order: 2),
        ]
        let tree = GoalTree(rootId: "r", goals: goals, levels: GoalLevels(levels: []))
        let edges = tree.edges(.hierarchy, activeLineage: [], fadeInactiveBranches: false)
        #expect(edges.axisAligned)
        #expect(edges.flow.isEmpty)
        #expect(edges.layers.count == 1)
        let segments = edges.layers[0].segments
        // r: a stub, one trunk and three branches; a: a stub, a trunk and one branch.
        #expect(segments.count == 8)
        #expect(segments.allSatisfy { $0.from.x == $0.to.x || $0.from.y == $0.to.y })

        let layout = GoalTree.HierarchyLayout.self
        let root = layout.handle(tree.nodes[0])
        let elbow = root.x - layout.stepOffset
        let trunks = segments.filter { $0.from.x == elbow && $0.to.x == elbow }
        let last = layout.handle(tree.nodes.first { $0.id == "c" }!)
        #expect(trunks == [GoalEdges.Segment(from: CGPoint(x: elbow, y: root.y), to: CGPoint(x: elbow, y: last.y))])
        // The merged edges cover exactly what each React Flow step edge would.
        for edge in tree.edges {
            let parent = tree.nodes.first { $0.id == edge.parentId }!, child = tree.nodes.first { $0.id == edge.childId }!
            let corner = layout.connector(from: parent, to: child)[2]
            #expect(segments.contains { $0.from == CGPoint(x: corner.x, y: corner.y) })
        }
        #expect(edges.bounds.minX == CGFloat(elbow))
    }

    @Test func edgeLayersStackAsTheWebStylesThem() {
        let goals = [
            goal("r", parent: nil, type: "UltimateGoal"), goal("a", parent: "r"),
            goal("done", parent: "r", completed: true), goal("idle", parent: "r"), goal("p", parent: "r", paused: true),
        ]
        let tree = GoalTree(rootId: "r", goals: goals, levels: GoalLevels(levels: []))
        let lineage = tree.activeLineage(evidence: ["a"])
        let positions = Dictionary(uniqueKeysWithValues: tree.nodes.enumerated().map { ($1.id, CGPoint(x: Double($0) * 100, y: 0)) })
        let edges = tree.edges(.tree(positions: positions, iconSize: 30), activeLineage: lineage, fadeInactiveBranches: true)

        // Faded (idle, then paused) under the glowing active branch; "done" is off the lineage, so it fades too.
        #expect(edges.layers.map(\.look.tier) == [.faded, .faded, .faded, .activeBranch])
        let faded = edges.layers.filter { $0.look.tier == .faded }
        #expect(faded.allSatisfy { $0.look.width == 1 })
        #expect(Set(faded.map(\.look.opacity)) == [0.16, 0.26])
        #expect(faded.contains { $0.look.ink == .completed })
        let active = edges.layers.last!
        #expect(active.look.ink == .activeBranch && active.look.width == 2.25 && active.look.opacity == 0.88)
        #expect(active.look.glows.map(\.radius) == [2, 7])
        // Straight lines between icon centres, and the journey flow over the active branch only.
        #expect(active.segments == [GoalEdges.Segment(from: CGPoint(x: 15, y: 15), to: CGPoint(x: 115, y: 15))])
        #expect(edges.flow.count == 1)
        #expect(edges.flow[0].look.dash == [7, 15])
        #expect(edges.flow[0].segments == active.segments)
        #expect(!edges.axisAligned)

        let unfaded = tree.edges(.tree(positions: positions, iconSize: 30), activeLineage: lineage, fadeInactiveBranches: false)
        #expect(unfaded.layers.map(\.look.tier) == [.plain, .completed, .activeBranch])
        #expect(unfaded.layers[0].segments.count == 2)
    }

    @MainActor @Test func aNodeReadsAsOneButtonWithItsMetaAndAddChild() {
        let goals = [goal("r", parent: nil, type: "UltimateGoal"), goal("a", parent: "r", type: "ShortTermGoal", deadline: "2030-01-01"),
                     goal("done", parent: "r", completed: true)]
        let tree = GoalTree(rootId: "r", goals: goals, levels: GoalLevels(levels: []))
        let node = tree.nodes.first { $0.id == "a" }!
        let due = GoalTiming.due(deadline: "2030-01-01", today: "2026-12-16")
        let display = GoalsModel.display(node, (completed: nil, age: "Age: 3d", due: due))
        #expect(display.addChild == "Immediate Goal")
        #expect(display.spoken == "a Age: 3d Due: \(due!.label) \(due!.description) + Add Immediate Goal")
        let completed = GoalsModel.display(tree.nodes.first { $0.id == "done" }!, (completed: "Completed: Dec 3", age: nil, due: nil))
        #expect(completed.addChild == nil)
        #expect(completed.spoken == "done Completed: Dec 3")
    }

    @MainActor @Test func anEmptyTreeSaysWhyAsTheWebDoes() {
        let scoped = GoalsModel.emptyState(visibleGoals: 0, scopedProgramName: "Winter woodshed", hideInactiveGoals: true)
        #expect(scoped?.title == "No visible goals in Winter woodshed")
        #expect(scoped?.description == "Show inactive or completed goals, or associate goals with this program.")
        #expect(GoalsModel.emptyState(visibleGoals: 0, scopedProgramName: nil, hideInactiveGoals: true)?.title
            == "No active goals in this view")
        #expect(GoalsModel.emptyState(visibleGoals: 0, scopedProgramName: nil, hideInactiveGoals: false) == nil)
        #expect(GoalsModel.emptyState(visibleGoals: 3, scopedProgramName: "Winter woodshed", hideInactiveGoals: true) == nil)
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
