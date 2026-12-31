import Foundation

/// flowTreeLayout.js `getLayoutedElements` for a goal tree, top to bottom: subtrees keep their order, sit as
/// close as their outlines allow, and each parent is centred over its children. Checked against
/// tests/fixtures/flow_tree_layout_cases.json, exported from the web's own layout.
public enum TreeLayout {
    /// FlowTreeNode.jsx draws tree-layout icons at 30 pt on every viewport (the compact `icon` is the layout's,
    /// not the drawn size), so edges meet at the corner plus 15.
    public static let nodeIconSize: Double = 30

    public struct Dimensions: Sendable, Equatable {
        public let width: Double
        public let height: Double
        public let icon: Double
        let nodeSep: Double
        let rankSep: Double
        let marginX: Double
        let marginY: Double

        /// FLOWTREE_LAYOUT_NODE_DIMENSIONS and the graph's spacing, compact on phones.
        public static let compact = Dimensions(width: 190, height: 70, icon: 22, nodeSep: 56, rankSep: 70, marginX: 16, marginY: 20)
        public static let regular = Dimensions(width: 250, height: 80, icon: 30, nodeSep: 100, rankSep: 100, marginX: 50, marginY: 50)
    }

    /// Each node's position: the top-left corner of its icon, which is centred in the node's box.
    public static func positions(nodes: [String], edges: [(String, String)], dimensions: Dimensions) -> [String: CGPoint] {
        guard !nodes.isEmpty else { return [:] }
        let known = Set(nodes)
        var children: [String: [String]] = [:]
        var childIds = Set<String>()
        for (source, target) in edges where known.contains(source) && known.contains(target) {
            children[source, default: []].append(target)
            childIds.insert(target)
        }
        // Every node is placed once, under the first parent that reaches it, so an edge that loops back is left out.
        // A loop that nothing leads to starts at its first node.
        var roots: [String] = []
        var branches: [String: [String]] = [:]
        func claim(_ id: String) {
            branches[id] = []
            for child in children[id] ?? [] where branches[child] == nil {
                branches[id]?.append(child)
                claim(child)
            }
        }
        for id in nodes.filter({ !childIds.contains($0) }) + nodes where branches[id] == nil {
            roots.append(id)
            claim(id)
        }
        var placer = Placer(children: branches, columnStep: dimensions.width + dimensions.nodeSep)
        let outline = placer.placeSiblings(roots)
        let originX = dimensions.marginX + dimensions.width / 2 - (outline.map(\.left).min() ?? 0)

        var result: [String: CGPoint] = [:]
        func position(_ id: String, parentX: Double, depth: Int) {
            let x = parentX + (placer.offsets[id] ?? 0)
            let y = dimensions.marginY + Double(depth) * (dimensions.height + dimensions.rankSep) + dimensions.height / 2
            result[id] = CGPoint(x: x - dimensions.icon / 2, y: y - dimensions.icon / 2)
            for child in branches[id] ?? [] { position(child, parentX: x, depth: depth + 1) }
        }
        for root in roots { position(root, parentX: originX, depth: 0) }
        return result
    }

    private struct Placer {
        /// The leftmost and rightmost x at one depth of a subtree.
        typealias Row = (left: Double, right: Double)

        let children: [String: [String]]
        let columnStep: Double
        /// Each node's x relative to its parent.
        var offsets: [String: Double] = [:]

        init(children: [String: [String]], columnStep: Double) {
            self.children = children
            self.columnStep = columnStep
        }

        mutating func measure(_ id: String) -> [Row] {
            [(left: 0, right: 0)] + placeSiblings(children[id] ?? [])
        }

        /// Places subtrees side by side; returns the group's outline.
        mutating func placeSiblings(_ ids: [String]) -> [Row] {
            guard !ids.isEmpty else { return [] }
            var outlines: [[Row]] = []
            for id in ids { outlines.append(measure(id)) }
            let gaps: [[Double]] = ids.indices.map { j in
                (0..<j).map { i in
                    zip(outlines[i], outlines[j]).reduce(0.0) { max($0, $1.0.right - $1.1.left + columnStep) }
                }
            }
            // Pack towards the left, then towards the right; the average spreads small subtrees evenly
            // between large ones and still keeps every gap.
            var packedLeft: [Double] = []
            for j in ids.indices {
                packedLeft.append(gaps[j].indices.reduce(0.0) { max($0, packedLeft[$1] + gaps[j][$1]) })
            }
            var packedRight = Array(repeating: packedLeft[ids.count - 1], count: ids.count)
            for j in ids.indices.reversed() {
                for i in gaps[j].indices { packedRight[i] = min(packedRight[i], packedRight[j] - gaps[j][i]) }
            }
            let xs = ids.indices.map { (packedLeft[$0] + packedRight[$0]) / 2 }
            let centre = (xs[0] + xs[ids.count - 1]) / 2

            var merged: [Row] = []
            for (i, id) in ids.enumerated() {
                let offset = xs[i] - centre
                offsets[id] = offset
                for (depth, row) in outlines[i].enumerated() {
                    let (left, right) = (row.left + offset, row.right + offset)
                    if depth < merged.count {
                        merged[depth] = (min(merged[depth].left, left), max(merged[depth].right, right))
                    } else {
                        merged.append((left, right))
                    }
                }
            }
            return merged
        }
    }
}
