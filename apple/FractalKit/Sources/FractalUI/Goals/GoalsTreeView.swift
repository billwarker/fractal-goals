import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// FlowTree.jsx in tree layout: goals where dagre places them (TreeLayout), each parent joined to its
/// children by straight lines between icon centres, active branches glowing with a dashed flow running
/// to the root. The view starts fitted to the layout's bounds (React Flow's `getViewportForBounds`,
/// 8% padding on phones), then pinch zooms (0.06 to 1.6) and drag pans.
struct TreeCanvas: View {
    let tree: GoalTree
    let model: GoalsModel
    let interactive: Bool
    var animated = false
    let open: (String) -> Void
    var addChild: (String) -> Void = { _ in }
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.viewport) private var viewport
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var camera = HierarchyCanvas.Camera()
    @State private var fittedTo: CGSize?
    @State private var gestureStart: HierarchyCanvas.Camera?

    private var dimensions: TreeLayout.Dimensions { viewport.isMobile ? .compact : .regular }
    private var dark: Bool { scheme == .dark }

    var body: some View {
        let positions = model.treePositions(dimensions)
        GeometryReader { box in
            ZStack(alignment: .topLeading) {
                edges(positions, in: box.size)
                content(positions)
                    .scaleEffect(camera.zoom, anchor: .topLeading)
                    .offset(x: camera.offset.x, y: camera.offset.y)
            }
            .opacity(interactive && fittedTo == nil ? 0 : 1)
            .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(interactive ? panZoom($camera, start: $gestureStart) : nil)
            .onAppear { fit(box.size, positions) }
            .onChange(of: box.size) { fit(box.size, positions, force: true) }
            .onChange(of: tree.nodes.map(\.id)) { fit(box.size, positions, force: true) }
        }
    }

    private func flowSize(_ positions: [String: CGPoint]) -> CGSize {
        CGSize(width: (positions.values.map(\.x).max() ?? 0) + dimensions.width + 200,
               height: (positions.values.map(\.y).max() ?? 0) + dimensions.height + 100)
    }

    private func content(_ positions: [String: CGPoint]) -> some View {
        let size = flowSize(positions)
        return ZStack(alignment: .topLeading) {
            ForEach(tree.nodes) { node in
                if let at = positions[node.id] {
                    FlowTreeNode(node: node, model: model, animated: animated, open: { open(node.id) }, addChild: { addChild(node.id) })
                        .opacity(model.isFaded(node.id) ? 0.35 : 1)
                        .offset(x: at.x, y: at.y)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// FlowTreeNode draws a 30×30 icon at the node's top-left corner, so edges meet at its centre (+15, +15).
    private static let iconSize: CGFloat = 30

    private func centre(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x + Self.iconSize / 2, y: point.y + Self.iconSize / 2)
    }

    /// Screen-space layered edges: viewport-sized Canvas with uniform pixel-snapped stroke widths
    /// and a single glow pass per active layer.
    private func edges(_ positions: [String: CGPoint], in size: CGSize) -> some View {
        let completed = Color(hex: model.levels.completedColor(dark: dark))
        let activeLine = ThemeColor("color-active-branch-line").color(dark: dark)
        let plainLine = ThemeColor("color-connection-line").color(dark: dark)
        let glow = dark ? 1.0 : 0.25
        let scale = max(displayScale, 1)
        let zoom = camera.zoom
        let offset = camera.offset
        let hasActiveEdges = tree.edges.contains {
            if case .active = tree.style($0, activeLineage: model.activeLineage) { return true }
            return false
        }

        return TimelineView(.animation(paused: reduceMotion || !interactive || !hasActiveEdges)) { timeline in
            // journeyFlowToRoot: the dash pattern travels 22 pt every 1.25 s, towards the root.
            let phase = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.25) / 1.25 * 22 * zoom
            Canvas { context, _ in
                func screen(_ pt: CGPoint) -> CGPoint {
                    CGPoint(x: pt.x * zoom + offset.x, y: pt.y * zoom + offset.y)
                }
                func strokeWidth(_ base: Double) -> CGFloat {
                    max(1 / scale, (CGFloat(base) * zoom * scale).rounded() / scale)
                }

                enum LayerKey: Hashable {
                    case plain(faded: Bool)
                    case completed(faded: Bool)
                    case active(completedColor: Bool, completedEdge: Bool)
                }

                var paths: [LayerKey: Path] = [:]
                for edge in tree.edges {
                    guard let from = positions[edge.parentId], let to = positions[edge.childId] else { continue }
                    let style = tree.style(edge, activeLineage: model.activeLineage)
                    let key: LayerKey = switch style {
                    case .plain: .plain(faded: model.isFaded(edge.childId))
                    case .completed: .completed(faded: model.isFaded(edge.childId))
                    case .active(let cc, let ce): .active(completedColor: cc, completedEdge: ce)
                    }
                    var path = paths[key] ?? Path()
                    path.move(to: screen(centre(from)))
                    path.addLine(to: screen(centre(to)))
                    paths[key] = path
                }

                let order: [LayerKey] = [
                    .plain(faded: true),
                    .plain(faded: false),
                    .completed(faded: true),
                    .completed(faded: false),
                    .active(completedColor: false, completedEdge: false),
                    .active(completedColor: false, completedEdge: true),
                    .active(completedColor: true, completedEdge: false),
                    .active(completedColor: true, completedEdge: true),
                ]

                for key in order {
                    guard let path = paths[key], !path.isEmpty else { continue }
                    switch key {
                    case .plain(let faded):
                        var layer = context
                        if faded { layer.opacity = 0.3 }
                        layer.stroke(path, with: .color(plainLine), style: StrokeStyle(lineWidth: strokeWidth(GoalTree.EdgeStyle.plain.width), lineCap: .round))
                    case .completed(let faded):
                        var layer = context
                        if faded { layer.opacity = 0.3 }
                        layer.stroke(path, with: .color(completed), style: StrokeStyle(lineWidth: strokeWidth(GoalTree.EdgeStyle.completed.width), lineCap: .round))
                    case .active(let completedColor, let completedEdge):
                        let color = completedColor ? completed : activeLine
                        let width = GoalTree.EdgeStyle.active(completedColor: completedColor, completedEdge: completedEdge).width
                        var glowing = context
                        glowing.addFilter(.shadow(color: color.opacity(0.55 * glow), radius: 2 * zoom))
                        glowing.addFilter(.shadow(color: color.opacity(0.24 * glow), radius: 7 * zoom))
                        glowing.opacity = 0.88
                        glowing.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: strokeWidth(width), lineCap: .round))
                        // The active-branch-flow overlay.
                        var flow = context
                        flow.addFilter(.shadow(color: color.opacity(0.62 * glow), radius: 3 * zoom))
                        flow.addFilter(.shadow(color: color.opacity(0.28 * glow), radius: 8 * zoom))
                        flow.opacity = 0.58
                        flow.stroke(path, with: .color(color),
                                    style: StrokeStyle(lineWidth: strokeWidth(2), lineCap: .round, dash: [7 * zoom, 15 * zoom], dashPhase: -phase))
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    /// getViewportForBounds over getGraphBounds: every node's layout box, centred, padded by 8% on phones.
    private func fit(_ size: CGSize, _ positions: [String: CGPoint], force: Bool = false) {
        guard size.width > 0, !positions.isEmpty, force || fittedTo != size else { return }
        let minX = positions.values.map(\.x).min()!, minY = positions.values.map(\.y).min()!
        let maxX = positions.values.map { $0.x + dimensions.width }.max()!
        let maxY = positions.values.map { $0.y + dimensions.height }.max()!
        let padding = viewport.isMobile ? 0.08 : 0.2
        let (minZoom, maxZoom) = viewport.isMobile ? (0.06, 1.6) : (0.1, 2.0)
        let zoom = min(maxZoom, max(minZoom, min(size.width / ((maxX - minX) * (1 + padding)),
                                                 size.height / ((maxY - minY) * (1 + padding)))))
        camera = .init(zoom: zoom, offset: CGPoint(x: size.width / 2 - (minX + (maxX - minX) / 2) * zoom,
                                                   y: size.height / 2 - (minY + (maxY - minY) / 2) * zoom))
        fittedTo = size
    }
}

/// FlowTreeNode.jsx in tree layout at phone width: the 30 pt icon at the layout's corner, then beside it
/// the name, "Age | Due" and "+ Add …", or the completed date.
/// @web flowTree/FlowTreeNode
struct FlowTreeNode: View {
    let node: GoalTree.Node
    let model: GoalsModel
    var animated = false
    let open: () -> Void
    var addChild: () -> Void = {}
    @Environment(\.colorScheme) private var scheme
    @Environment(\.viewport) private var viewport

    var body: some View {
        let dark = scheme == .dark
        let levels = model.levels
        let color = node.completed ? levels.completedColor(dark: dark) : levels.color(for: node.goal, dark: dark)
        let secondary = node.completed ? levels.completedSecondaryColor(dark: dark) : levels.secondaryColor(for: node.goal, dark: dark)
        let mobile = viewport.isMobile
        let ultimate = node.type == "UltimateGoal"
        let size: CGFloat = mobile ? (ultimate ? 13 : 12) : (ultimate ? 16 : 14)
        HStack(alignment: .top, spacing: mobile ? 8 : 12) {
            GoalIcon(shape: levels.icon(for: node.goal), color: Color(hex: color), secondaryColor: Color(hex: secondary),
                     isSmart: node.isSmart, size: 30, animated: animated, reduced: true)
                .shadow(color: node.completed ? Color(hex: color).opacity(0.6) : .clear, radius: 3)
                .frame(width: 30, height: 30)
                .overlay(alignment: .leading) { stepNumber }
                .onActivate(perform: open)
            VStack(alignment: .leading, spacing: 0) {
                // .nodeLabel: one line, or wrapped at 132 pt (200 wider) once longer than 30 characters.
                Text(node.name)
                    .font(Metric.font(size: size, weight: ultimate ? .bold : .semibold))
                    .lineHeight(size, size * 1.3)
                    .foregroundStyle(node.completed ? AnyShapeStyle(Color(hex: color)) : AnyShapeStyle(Palette.textPrimary))
                    .fixedSize(horizontal: node.name.count <= 30, vertical: true)
                    .frame(maxWidth: node.name.count > 30 ? (mobile ? 132 : 200) : nil, alignment: .leading)
                    .onActivate(perform: open)
                meta(color: color, mobile: mobile)
            }
            .fixedSize()
        }
        .fixedSize()
        .opacity(node.paused ? 0.6 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var stepNumber: some View {
        if let step = node.sequencePosition {
            Text("\(step)")
                .font(Metric.font(size: 10, weight: .bold)).monospacedDigit()
                .foregroundStyle(Palette.textSecondary)
                .padding(.horizontal, 3)
                .frame(minWidth: 16, minHeight: 16)
                .background(Palette.card, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.border, lineWidth: 1))
                .fixedSize()
                .alignmentGuide(.leading) { $0[.trailing] + 6 }
                .accessibilityLabel("Step \(step) in sequence")
        }
    }

    @ViewBuilder private func meta(color: String, mobile: Bool) -> some View {
        let meta = model.meta(node)
        if let completed = meta.completed {
            Text(completed).font(Metric.font("xs", weight: .bold)).foregroundStyle(Color(hex: color)).padding(.top, Metric.spacing("2xs"))
        } else {
            HStack(spacing: 0) {
                if let age = meta.age { Text(age) }
                if meta.age != nil, meta.due != nil { Text("|").padding(.horizontal, 6) }
                if let due = meta.due {
                    Text("Due: \(due.label)")
                        .fontWeight(.bold).monospacedDigit()
                        .foregroundStyle(due.tone == .overdue ? Palette.danger : due.tone == .soon ? Palette.warning : Palette.success)
                        .accessibilityLabel("Due: \(due.label) \(due.description)")
                }
            }
            .font(Metric.font(size: mobile ? 10 : 12))
            .foregroundStyle(Palette.textSecondary)
            .padding(.top, Metric.spacing("2xs"))
            if let child = GoalTree.childTypeName(for: node.type) {
                Text("+ Add \(child)")
                    .font(Metric.font(size: mobile ? 10 : 11, weight: .bold)).underline()
                    .foregroundStyle(ThemeColor("color-mode-sets"))
                    .padding(.top, Metric.spacing("xs"))
                    .onActivate(perform: addChild)
            }
        }
    }
}

/// Pinch to zoom about the pinch (0.06 to 1.6) and drag to pan, as React Flow does on phones.
@MainActor
func panZoom(_ camera: Binding<HierarchyCanvas.Camera>, start: Binding<HierarchyCanvas.Camera?>) -> some Gesture {
    let pinch = MagnifyGesture()
        .onChanged { value in
            let from = start.wrappedValue ?? camera.wrappedValue
            start.wrappedValue = from
            let zoom = min(1.6, max(0.06, from.zoom * value.magnification))
            let anchor = value.startLocation
            camera.wrappedValue = .init(zoom: zoom, offset: CGPoint(
                x: anchor.x - (anchor.x - from.offset.x) * zoom / from.zoom,
                y: anchor.y - (anchor.y - from.offset.y) * zoom / from.zoom))
        }
        .onEnded { _ in start.wrappedValue = nil }
    let pan = DragGesture(minimumDistance: 4)
        .onChanged { value in
            let from = start.wrappedValue ?? camera.wrappedValue
            start.wrappedValue = from
            camera.wrappedValue.offset = CGPoint(x: from.offset.x + value.translation.width, y: from.offset.y + value.translation.height)
        }
        .onEnded { _ in start.wrappedValue = nil }
    return SimultaneousGesture(pinch, pan)
}
