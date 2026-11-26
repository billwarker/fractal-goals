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
    @Environment(\.colorScheme) private var scheme
    /// Off for snapshots, which can't draw inside a scroll view.
    var scrolls = true

    var body: some View {
        VStack(spacing: 0) {
            FractalHeader(rootId: model.rootId, current: .goals, rootGoal: model.root, levels: model.levels, path: $path)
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
        .background(Palette.appBackground)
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
                    Text("\(step)").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.textSecondary)
                        .offset(x: -14, y: 4)
                        .accessibilityLabel("Step \(step) in sequence")
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(node.name)
                    .font(.system(size: node.type == "UltimateGoal" ? 15 : 13, weight: node.type == "UltimateGoal" ? .bold : .semibold))
                    .foregroundStyle(node.completed ? AnyShapeStyle(Color(hex: color)) : AnyShapeStyle(Palette.textPrimary))
                    .lineLimit(2)
                    .frame(maxWidth: 220, alignment: .leading)
                    .opacity(node.paused ? 0.6 : 1)
                if let completed = meta.completed {
                    Text(completed).font(.system(size: 11)).foregroundStyle(Color(hex: color))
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
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.textSecondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(node.paused ? "Paused" : "")
    }
}

/// components/layout/NavigationHeader.jsx at phone width: the fractal, the sections, Settings and Exit.
struct FractalHeader: View {
    enum Section: String, CaseIterable {
        case goals, programs, sessions, notes, analytics

        /// Native where the screen is (apple/PARITY.md), the embedded web where it isn't yet.
        func route(_ rootId: String) -> Route {
            switch self {
            case .goals: .goals(rootId: rootId)
            case .sessions: .sessions(rootId: rootId)
            case .notes: .notes(rootId: rootId)
            default: .web("/\(rootId)/\(rawValue)")
            }
        }
    }

    let rootId: String
    let current: Section
    let rootGoal: JSONValue?
    let levels: GoalLevels
    @Binding var path: [Route]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: Metric.spacing("sm")) {
            HStack(spacing: Metric.spacing("md")) {
                if let rootGoal {
                    GoalIcon(shape: levels.icon(for: rootGoal),
                             color: Color(hex: levels.color(for: rootGoal, dark: scheme == .dark)),
                             secondaryColor: Color(hex: levels.secondaryColor(for: rootGoal, dark: scheme == .dark)),
                             isSmart: rootGoal["is_smart"]?.bool ?? false, size: 30)
                    Text(rootGoal["name"]?.string ?? "").font(Metric.font("md", weight: .bold))
                        .foregroundStyle(Palette.textPrimary).lineLimit(1)
                }
                Spacer()
                headerButton("SETTINGS") { path.append(.web("/\(rootId)/\(current.rawValue)?settings=general")) }
                headerButton("EXIT") { path.removeAll() }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Metric.spacing("lg")) {
                    ForEach(Section.allCases, id: \.self) { section in
                        Button(section.rawValue.uppercased()) {
                            guard section != current else { return }
                            path.append(section.route(rootId))
                        }
                        .font(Metric.font("sm", weight: section == current ? .bold : .medium))
                        .foregroundStyle(section == current ? AnyShapeStyle(Palette.textPrimary) : AnyShapeStyle(Palette.textSecondary))
                        .accessibilityAddTraits(section == current ? .isSelected : [])
                    }
                }
            }
        }
        .padding(.horizontal, Metric.spacing("md"))
        .padding(.vertical, Metric.spacing("sm"))
        .background(Palette.header)
    }

    private func headerButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textPrimary)
    }
}
