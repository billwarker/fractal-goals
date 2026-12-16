import Foundation

/// flowTreeLayout.js `getLayoutedElements` (dagre, top to bottom, siblings kept in order) for a goal
/// tree. Dagre doubles every edge's length to leave room for labels, so each edge passes through a
/// zero-width dummy node in the rank between parent and child; x is then placed by Brandes–Köpf
/// (four alignments, compacted, balanced), as `lib/position/bk.ts` does. Checked against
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
        let edgeSep = 20.0

        /// FLOWTREE_LAYOUT_NODE_DIMENSIONS and the graph's spacing, compact on phones.
        public static let compact = Dimensions(width: 190, height: 70, icon: 22, nodeSep: 56, rankSep: 70, marginX: 16, marginY: 20)
        public static let regular = Dimensions(width: 250, height: 80, icon: 30, nodeSep: 100, rankSep: 100, marginX: 50, marginY: 50)
    }

    /// Each node's position: the top-left corner of its icon, which is centred on dagre's node centre.
    public static func positions(nodes: [String], edges: [(String, String)], dimensions: Dimensions) -> [String: CGPoint] {
        guard !nodes.isEmpty else { return [:] }
        let graph = Graph(nodes: nodes, edges: edges, dimensions: dimensions)
        let xs = graph.positionX()
        let realCount = nodes.count
        let minX = (0..<realCount).map { xs[$0] - dimensions.width / 2 }.min() ?? 0
        var result: [String: CGPoint] = [:]
        for (index, id) in nodes.enumerated() {
            let x = xs[index] - minX + dimensions.marginX
            let depth = Double(graph.rank[index] / 2)
            let y = dimensions.marginY + depth * (dimensions.height + dimensions.rankSep) + dimensions.height / 2
            result[id] = CGPoint(x: x - dimensions.icon / 2, y: y - dimensions.icon / 2)
        }
        return result
    }

    /// The layout graph: the real nodes in order, then one dummy per edge, in edge order.
    struct Graph {
        let dimensions: Dimensions
        var width: [Double] = []
        var dummy: [Bool] = []
        var rank: [Int] = []
        var successors: [[Int]] = []
        var predecessors: [[Int]] = []
        /// Each rank's nodes in order (`buildLayerMatrix` after `initOrder`).
        var layers: [[Int]] = []

        init(nodes: [String], edges: [(String, String)], dimensions: Dimensions) {
            self.dimensions = dimensions
            let index = Dictionary(nodes.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            let count = nodes.count
            width = Array(repeating: dimensions.width, count: count)
            dummy = Array(repeating: false, count: count)
            successors = Array(repeating: [], count: count)
            predecessors = Array(repeating: [], count: count)
            var parent: [Int?] = Array(repeating: nil, count: count)
            var links: [(Int, Int)] = []
            for (source, target) in edges {
                guard let v = index[source], let w = index[target] else { continue }
                links.append((v, w))
                parent[w] = v
            }
            // Ranks: twice the depth (the doubled edge length), dummies between.
            func depth(_ node: Int) -> Int {
                var depth = 0
                var current = parent[node]
                while let next = current, depth <= count {
                    depth += 1
                    current = parent[next]
                }
                return depth
            }
            rank = (0..<count).map { depth($0) * 2 }
            for (v, w) in links {
                let d = width.count
                width.append(0)
                dummy.append(true)
                rank.append(rank[v] + 1)
                successors.append([w])
                predecessors.append([v])
                successors[v].append(d)
                predecessors[w].append(d)
            }
            // initOrder: a depth-first walk from the lowest ranks, each node placed in its rank when first seen.
            let maxRank = rank.max() ?? 0
            layers = Array(repeating: [], count: maxRank + 1)
            var visited = Array(repeating: false, count: width.count)
            func visit(_ node: Int) {
                guard !visited[node] else { return }
                visited[node] = true
                layers[rank[node]].append(node)
                successors[node].forEach(visit)
            }
            let ordered = (0..<width.count).sorted { rank[$0] == rank[$1] ? $0 < $1 : rank[$0] < rank[$1] }
            ordered.forEach(visit)
        }

        /// `sep`: half of each width, and half the node or edge separation for each side.
        func separation(_ v: Int, _ u: Int) -> Double {
            width[v] / 2 + (dummy[v] ? dimensions.edgeSep : dimensions.nodeSep) / 2
                + (dummy[u] ? dimensions.edgeSep : dimensions.nodeSep) / 2 + width[u] / 2
        }

        /// `positionX`: the four alignments, the narrowest as reference, balanced to the median pair.
        func positionX() -> [Double] {
            var alignments: [[Double]] = []
            for up in [true, false] {
                for left in [true, false] {
                    var layering = up ? layers : layers.reversed()
                    if !left { layering = layering.map { $0.reversed() } }
                    let (root, _) = verticalAlignment(layering, neighbours: up ? predecessors : successors)
                    var xs = horizontalCompaction(layering, root: root)
                    if !left { xs = xs.map { -$0 } }
                    alignments.append(xs)
                }
            }
            // findSmallestWidthAlignment: ul, ur, dl, dr; the first of equal widths.
            var smallest = 0
            var smallestWidth = Double.infinity
            for (index, xs) in alignments.enumerated() {
                let max = xs.indices.map { xs[$0] + width[$0] / 2 }.max() ?? 0
                let min = xs.indices.map { xs[$0] - width[$0] / 2 }.min() ?? 0
                if max - min < smallestWidth {
                    smallestWidth = max - min
                    smallest = index
                }
            }
            // alignCoordinates: left alignments to the reference's minimum, right ones to its maximum.
            let reference = alignments[smallest]
            let (refMin, refMax) = (reference.min() ?? 0, reference.max() ?? 0)
            for index in alignments.indices where index != smallest {
                let xs = alignments[index]
                let delta = index % 2 == 0 ? refMin - (xs.min() ?? 0) : refMax - (xs.max() ?? 0)
                if delta != 0 { alignments[index] = xs.map { $0 + delta } }
            }
            // balance: the mean of the middle two.
            return width.indices.map { node in
                let values = alignments.map { $0[node] }.sorted()
                return (values[1] + values[2]) / 2
            }
        }

        /// `verticalAlignment`: each node joins the median of its neighbours in the previous layer.
        func verticalAlignment(_ layering: [[Int]], neighbours: [[Int]]) -> (root: [Int], align: [Int]) {
            var root = Array(width.indices)
            var align = Array(width.indices)
            var pos = Array(repeating: 0, count: width.count)
            for layer in layering { for (order, node) in layer.enumerated() { pos[node] = order } }
            for layer in layering {
                var previous = -1
                for v in layer {
                    let ws = neighbours[v].sorted { pos[$0] < pos[$1] }
                    guard !ws.isEmpty else { continue }
                    let middle = Double(ws.count - 1) / 2
                    var i = Int(middle.rounded(.down))
                    while i <= Int(middle.rounded(.up)) {
                        let w = ws[i]
                        if align[v] == v, previous < pos[w] {
                            align[w] = v
                            root[v] = root[w]
                            align[v] = root[w]
                            previous = pos[w]
                        }
                        i += 1
                    }
                }
            }
            return (root, align)
        }

        /// `horizontalCompaction`: blocks placed as far left as their separations allow, then pulled right
        /// towards their successors.
        func horizontalCompaction(_ layering: [[Int]], root: [Int]) -> [Double] {
            var blockEdges: [Int: [Int: Double]] = [:]
            var incoming: [Int: [Int: Double]] = [:]
            var blocks: [Int] = []
            var seen = Set<Int>()
            for layer in layering {
                var previous: Int?
                for v in layer {
                    let vRoot = root[v]
                    if seen.insert(vRoot).inserted { blocks.append(vRoot) }
                    if let u = previous {
                        let uRoot = root[u]
                        let weight = max(separation(v, u), blockEdges[uRoot]?[vRoot] ?? 0)
                        blockEdges[uRoot, default: [:]][vRoot] = weight
                        incoming[vRoot, default: [:]][uRoot] = weight
                    }
                    previous = v
                }
            }
            // Both passes walk each layer's chain of blocks depth first, as dagre recurses, but with a stack of their
            // own: a chain is as long as the widest layer (1,500 leaves and their dummies on a 2,000-goal tree), far
            // deeper than a thread's stack allows. A block is finished once everything it depends on is.
            var xs: [Int: Double] = [:]
            func place(_ start: Int) {
                var stack = [(block: start, ready: false)]
                while let (block, ready) = stack.popLast() {
                    guard xs[block] == nil else { continue }
                    let before = incoming[block] ?? [:]
                    if ready {
                        xs[block] = before.reduce(0.0) { result, edge in max(result, (xs[edge.key] ?? 0) + edge.value) }
                    } else {
                        stack.append((block, true))
                        for previous in before.keys where xs[previous] == nil { stack.append((previous, false)) }
                    }
                }
            }
            blocks.forEach(place)
            var settled = Set<Int>()
            func pull(_ start: Int) {
                var stack = [(block: start, ready: false)]
                while let (block, ready) = stack.popLast() {
                    let out = blockEdges[block] ?? [:]
                    if ready {
                        if !out.isEmpty {
                            let limit = out.reduce(Double.infinity) { result, edge in min(result, (xs[edge.key] ?? 0) - edge.value) }
                            xs[block] = max(xs[block] ?? 0, limit)
                        }
                    } else if settled.insert(block).inserted {
                        stack.append((block, true))
                        for next in out.keys { stack.append((next, false)) }
                    }
                }
            }
            blocks.forEach(pull)
            return width.indices.map { xs[root[$0]] ?? 0 }
        }
    }
}
