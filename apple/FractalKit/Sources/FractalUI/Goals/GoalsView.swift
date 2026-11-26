import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// The Goals page in hierarchy mode, as phones show it: the mobile header, then the tree as indented rows
/// joined by elbow lines (FlowTree.jsx with flowTreeLayout.js `getHierarchyLayoutedElements`).
struct GoalsView: View {
    @State var model: GoalsModel
    @Binding var path: [Route]
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    /// Off for snapshots, which can't draw inside a scroll view.
    var scrolls = true

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(model: HeaderModel(app: app, rootId: model.rootId), current: .goals, path: $path)
            Group {
                if let tree = model.tree {
                    if scrolls {
                        ScrollView([.vertical, .horizontal]) { canvas(tree) }
                    } else {
                        canvas(tree).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .gridPaper()
        .task { await model.observe() }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private var dark: Bool { scheme == .dark }

    private func canvas(_ tree: GoalTree) -> some View {
        let layout = GoalTree.HierarchyLayout.self
        let width = (tree.nodes.map { layout.position($0).x }.max() ?? 0) + 320
        let height = (tree.nodes.map { layout.position($0).y }.max() ?? 0) + layout.rowHeight
        let byId = Dictionary(uniqueKeysWithValues: tree.nodes.map { ($0.id, $0) })
        let completed = Color(hex: model.levels.completedColor(dark: dark))
        return ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for edge in tree.edges {
                    guard let parent = byId[edge.parentId], let child = byId[edge.childId] else { continue }
                    let from = layout.position(parent), to = layout.position(child)
                    let half = layout.iconSize / 2
                    var line = Path()
                    // Down from under the parent's icon, then across to the child's, stopping short of both.
                    line.move(to: CGPoint(x: from.x + half, y: from.y + layout.iconSize + 2))
                    line.addLine(to: CGPoint(x: from.x + half, y: to.y + half))
                    line.addLine(to: CGPoint(x: to.x - 2, y: to.y + half))
                    context.stroke(line, with: edge.completed ? .color(completed) : .style(ThemeColor("color-connection-line")),
                                   lineWidth: edge.completed ? 2.5 : 1.5)
                }
            }
            .frame(width: width, height: height)
            ForEach(tree.nodes) { node in
                let position = layout.position(node)
                Button { path.append(.web("/\(model.rootId)/goals?goal=\(node.id)")) } label: { nodeView(node) }
                    .buttonStyle(.plain)
                    .offset(x: position.x, y: position.y)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }

    private func nodeView(_ node: GoalTree.Node) -> some View {
        let levels = model.levels
        let color = node.completed ? levels.completedColor(dark: dark) : levels.color(for: node.goal, dark: dark)
        let secondary = node.completed ? levels.completedSecondaryColor(dark: dark) : levels.secondaryColor(for: node.goal, dark: dark)
        let meta = model.meta(node)
        return HStack(alignment: .top, spacing: Metric.spacing("sm")) {
            ZStack(alignment: .topLeading) {
                GoalIcon(shape: levels.icon(for: node.goal), color: Color(hex: color), secondaryColor: Color(hex: secondary),
                         isSmart: node.isSmart, size: GoalTree.HierarchyLayout.iconSize)
                    .shadow(color: node.completed ? Color(hex: color).opacity(0.6) : .clear, radius: 3)
                if let step = node.sequencePosition {
                    Text("\(step)").font(Metric.font(size: 10, weight: .bold)).foregroundStyle(Palette.textSecondary)
                        .offset(x: -14, y: 4)
                        .accessibilityLabel("Step \(step) in sequence")
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(node.name)
                    .font(Metric.font(size: node.type == "UltimateGoal" ? 15 : 13, weight: node.type == "UltimateGoal" ? .bold : .semibold))
                    .foregroundStyle(node.completed ? AnyShapeStyle(Color(hex: color)) : AnyShapeStyle(Palette.textPrimary))
                    .lineLimit(2)
                    .frame(maxWidth: 220, alignment: .leading)
                    .opacity(node.paused ? 0.6 : 1)
                if let completed = meta.completed {
                    Text(completed).font(Metric.font(size: 11)).foregroundStyle(Color(hex: color))
                } else if meta.age != nil || meta.due != nil {
                    HStack(spacing: 4) {
                        if let age = meta.age { Text(age) }
                        if meta.age != nil, meta.due != nil { Text("|").foregroundStyle(Palette.textMuted) }
                        if let due = meta.due {
                            Text("Due: \(due.label)")
                                .foregroundStyle(due.tone == .overdue ? AnyShapeStyle(Palette.danger)
                                                 : due.tone == .soon ? AnyShapeStyle(Palette.warning) : AnyShapeStyle(Palette.textSecondary))
                                .accessibilityLabel(due.description)
                        }
                    }
                    .font(Metric.font(size: 11))
                    .foregroundStyle(Palette.textSecondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(node.paused ? "Paused" : "")
    }
}
