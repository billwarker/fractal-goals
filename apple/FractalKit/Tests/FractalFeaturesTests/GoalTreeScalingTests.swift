import FractalAPI
import Foundation
import Testing
@testable import FractalFeatures

/// The Goals tree's pipeline (the tree, the active lineage, the tree layout, both layouts' edges) grows in step with
/// the fractal, so a 2,000-goal tree costs about what its size says (planning/iphone-goals-tree-performance-2026-12-16.md).
/// Times are compared with each other, not with a budget, so the check holds on any machine: ten times the goals may
/// take up to fifteen times as long (linear is ten; quadratic would be a hundred).
@Suite("The Goals tree's pipeline scales with the fractal")
struct GoalTreeScalingTests {
    /// A fractal shaped like the large seed's 2,000-goal one: about eight children a goal near the top, four below.
    static func goals(_ count: Int) -> (goals: [JSONValue], evidence: Set<String>) {
        var goals: [JSONValue] = [["id": "r", "name": "Root", "type": "UltimateGoal", "completed": false,
                                   "attributes": ["parent_id": .null, "sort_order": 0, "created_at": "2026-01-01"]]]
        var level = ["r"]
        var evidence = Set<String>()
        let types = ["LongTermGoal", "MidTermGoal", "ShortTermGoal", "ImmediateGoal"]
        var rank = 0
        while goals.count < count {
            var next: [String] = []
            let perParent = rank < 2 ? 8 : 4
            for parent in level {
                for index in 0..<perParent where goals.count < count {
                    let id = "\(parent)-\(index)"
                    goals.append(["id": .string(id), "name": .string("Goal \(id)"), "type": .string(types[min(rank, 3)]),
                                  "completed": .bool(index % 3 == 0), "deadline": "2027-01-01",
                                  "attributes": ["parent_id": .string(parent), "sort_order": .number(Double(index)),
                                                 "created_at": "2026-01-01"]])
                    if goals.count % 20 == 7 { evidence.insert(id) }
                    next.append(id)
                }
            }
            level = next
            rank += 1
        }
        return (goals, evidence)
    }

    /// The pipeline's time for a fractal of `count` goals, the best of three runs.
    static func pipeline(_ count: Int) -> Duration {
        let (goals, evidence) = goals(count)
        let levels = GoalLevels(levels: [])
        return (0..<3).map { _ in
            ContinuousClock().measure {
                let full = GoalTree(rootId: "r", goals: goals, levels: levels)
                let lineage = full.activeLineage(evidence: evidence)
                let tree = GoalTree(rootId: "r", goals: goals, levels: levels, activeLineage: lineage)
                let positions = tree.treePositions(.compact)
                _ = tree.edges(.hierarchy, activeLineage: lineage, fadeInactiveBranches: true)
                _ = tree.edges(.tree(positions: positions, iconSize: TreeLayout.nodeIconSize), activeLineage: lineage,
                               fadeInactiveBranches: true)
            }
        }.min()!
    }

    @Test func theDrawingWindowCoversTheScreenAndOneScreenAround() {
        let size = CGSize(width: 400, height: 800)
        let zoom = 0.5, offset = CGPoint(x: -1_000, y: -3_000)
        let window = GoalsViewport.window(zoom: zoom, offset: offset, size: size)
        let screen = CGRect(x: -offset.x / zoom, y: -offset.y / zoom, width: size.width / zoom, height: size.height / zoom)
        #expect(window.contains(screen.insetBy(dx: -size.width / zoom, dy: -size.height / zoom)))
        // Snapped to tiles: a small pan leaves it alone, so the node layers aren't rebuilt for it.
        #expect(GoalsViewport.window(zoom: zoom, offset: CGPoint(x: offset.x - 3, y: offset.y + 5), size: size) == window)
        // Zooming in past a half-octave step draws a smaller part.
        #expect(GoalsViewport.window(zoom: zoom * 1.5, offset: offset, size: size).width < window.width)
        // Panning a whole screen away moves it.
        #expect(GoalsViewport.window(zoom: zoom, offset: CGPoint(x: offset.x, y: offset.y - size.height * 2), size: size) != window)
    }

    @Test func tenTimesTheGoalsTakesAboutTenTimesAsLong() {
        _ = Self.pipeline(100)
        let small = Self.pipeline(300)
        let large = Self.pipeline(3_000)
        let ratio = large / small
        print("Goals pipeline: 300 goals \(small), 3,000 goals \(large), ratio \(ratio)")
        #expect(ratio < 15, "300 goals took \(small), 3,000 took \(large): \(ratio)× (linear would be about 10×)")
    }
}
