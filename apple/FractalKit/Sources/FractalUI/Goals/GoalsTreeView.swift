import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// FlowTree.jsx in tree layout: goals where dagre places them (TreeLayout), each parent joined to its
/// children by straight lines between icon centres, active branches glowing with a dashed flow running
/// to the root. The view starts fitted to the layout's bounds (React Flow's `getViewportForBounds`,
/// 8% padding on phones), then pinch zooms (0.06 to 1.6) and drag pans.
// @web FlowTree
struct TreeCanvas: View {
    let tree: GoalTree
    let model: GoalsModel
    let interactive: Bool
    var animated = false
    let open: (String) -> Void
    var addChild: (String) -> Void = { _ in }
    @Environment(\.colorScheme) private var scheme
    @Environment(\.viewport) private var viewport
    @State private var camera = HierarchyCanvas.Camera()
    @State private var fittedTo: CGSize?
    @State private var gestureStart: HierarchyCanvas.Camera?
    @State private var selectedEdge: SelectedEdge?

    private var dimensions: TreeLayout.Dimensions { viewport.isMobile ? .compact : .regular }
    private var dark: Bool { scheme == .dark }

    var body: some View {
        let positions = model.treePositions(dimensions)
        GeometryReader { box in
            ZStack(alignment: .topLeading) {
                GoalEdgesCanvas(edges: model.treeEdges(dimensions), camera: camera,
                                completedColor: Color(hex: model.levels.completedColor(dark: dark)),
                                animatesFlow: interactive)
                content(positions)
                    .scaleEffect(camera.zoom, anchor: .topLeading)
                    .offset(x: camera.offset.x, y: camera.offset.y)
            }
            .opacity(interactive && fittedTo == nil ? 0 : 1)
            .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(interactive ? panZoom($camera, start: $gestureStart) : nil)
            .modifier(GoalCanvasEdgeDetails(model: model, selected: $selectedEdge))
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
            if interactive && model.showTimeSplit {
                EdgeShareLabels(hits: model.treeEdgeHits(dimensions), model: model) { hit in
                    selectedEdge = SelectedEdge(hit: hit, anchor: hit.screenLabel(camera))
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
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
