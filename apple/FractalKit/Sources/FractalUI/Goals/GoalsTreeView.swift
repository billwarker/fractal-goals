import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// FlowTree.jsx in tree layout: goals where dagre places them (TreeLayout), each parent joined to its
/// children by straight lines between icon centres, active branches glowing with a dashed flow running
/// to the root. The view starts fitted to the layout's bounds (React Flow's `getViewportForBounds`,
/// 8% padding on phones), then pinch zooms (0.06 to 1.6) and drag pans. As in HierarchyCanvas, a pan or zoom moves
/// the nodes as one layer without rebuilding them, and nodes far off screen aren't drawn (GoalsViewport).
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
    @State private var iconCache = TreeIcons.Cache()

    private var dimensions: TreeLayout.Dimensions { viewport.isMobile ? .compact : .regular }
    private var dark: Bool { scheme == .dark }

    var body: some View {
        let positions = model.treePositions(dimensions)
        GeometryReader { box in
            // Until the first fit lands, draw as it will, so the first frame is already fitted.
            let camera = fittedTo == nil ? fit(box.size, positions) ?? self.camera : self.camera
            ZStack(alignment: .topLeading) {
                GoalEdgesCanvas(edges: model.treeEdges(dimensions), camera: camera,
                                completedColor: Color(hex: model.levels.completedColor(dark: dark)),
                                animatesFlow: interactive)
                if camera.zoom < GoalsViewport.detailZoom {
                    TreeIcons(icons: icons(positions), camera: camera)
                } else {
                    TreeNodes(tree: tree, model: model, revision: model.revision, animated: animated, positions: positions,
                              dimensions: dimensions,
                              window: GoalsViewport.window(zoom: camera.zoom, offset: camera.offset, size: box.size,
                                                           within: model.treeExtent(dimensions)),
                              open: open, addChild: addChild)
                        .equatable()
                        .scaleEffect(camera.zoom, anchor: .topLeading)
                        .offset(x: camera.offset.x, y: camera.offset.y)
                }
            }
            .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(interactive ? panZoom($camera, start: $gestureStart, label: "goals.tree") : nil)
            .onAppear { refit(box.size, positions) }
            .onChange(of: box.size) { refit(box.size, positions) }
            .onChange(of: model.layoutRevision) { refit(box.size, model.treePositions(dimensions)) }
        }
    }

    /// Each goal's icon for TreeIcons, its colours resolved once per tree and theme.
    private func icons(_ positions: [String: CGPoint]) -> [TreeIcons.Icon] {
        let key = "\(model.revision)|\(dark)|\(dimensions.width)"
        if iconCache.key == key { return iconCache.icons }
        let levels = model.levels
        iconCache.icons = tree.nodes.compactMap { node in
            guard let corner = positions[node.id] else { return nil }
            let color = node.completed ? levels.completedColor(dark: dark) : levels.color(for: node.goal, dark: dark)
            let secondary = node.completed ? levels.completedSecondaryColor(dark: dark) : levels.secondaryColor(for: node.goal, dark: dark)
            return TreeIcons.Icon(corner: corner, shape: levels.icon(for: node.goal), color: Color(hex: color),
                                  secondary: Color(hex: secondary), isSmart: node.isSmart,
                                  opacity: (model.isFaded(node.id) ? 0.35 : 1) * (node.paused ? 0.6 : 1))
        }
        iconCache.key = key
        return iconCache.icons
    }

    private func refit(_ size: CGSize, _ positions: [String: CGPoint]) {
        guard let fitted = fit(size, positions) else { return }
        camera = fitted
        fittedTo = size
    }

    /// getViewportForBounds over getGraphBounds: every node's layout box, centred, padded by 8% on phones.
    private func fit(_ size: CGSize, _ positions: [String: CGPoint]) -> HierarchyCanvas.Camera? {
        guard size.width > 0, !positions.isEmpty else { return nil }
        let minX = positions.values.map(\.x).min()!, minY = positions.values.map(\.y).min()!
        let maxX = positions.values.map { $0.x + dimensions.width }.max()!
        let maxY = positions.values.map { $0.y + dimensions.height }.max()!
        let padding = viewport.isMobile ? 0.08 : 0.2
        let (minZoom, maxZoom) = viewport.isMobile ? (0.06, 1.6) : (0.1, 2.0)
        let zoom = min(maxZoom, max(minZoom, min(size.width / ((maxX - minX) * (1 + padding)),
                                                 size.height / ((maxY - minY) * (1 + padding)))))
        return .init(zoom: zoom, offset: CGPoint(x: size.width / 2 - (minX + (maxX - minX) / 2) * zoom,
                                                 y: size.height / 2 - (minY + (maxY - minY) / 2) * zoom))
    }
}

/// The tree layout zoomed out past GoalsViewport.detailZoom: each goal's icon, drawn in one canvas in screen space,
/// as FlowTreeNode draws it (GoalIcon's own drawing, still), or a dot of its colour once too small to tell its shape.
/// The names would be smudges this small, and a canvas costs one draw where two thousand nodes cost two thousand views.
private struct TreeIcons: View {
    struct Icon {
        let corner: CGPoint
        let shape: String
        let color: Color
        let secondary: Color
        let isSmart: Bool
        let opacity: Double
    }

    /// The icons, kept between frames: a class, so filling it while drawing doesn't change the view's state.
    final class Cache {
        var key = ""
        var icons: [Icon] = []
    }

    let icons: [Icon]
    let camera: HierarchyCanvas.Camera

    var body: some View {
        Canvas { context, size in
            let side = TreeLayout.nodeIconSize * camera.zoom
            let screen = CGRect(origin: .zero, size: size).insetBy(dx: -side, dy: -side)
            for icon in icons {
                let rect = CGRect(x: icon.corner.x * camera.zoom + camera.offset.x, y: icon.corner.y * camera.zoom + camera.offset.y,
                                  width: side, height: side)
                guard screen.intersects(rect) else { continue }
                var layer = context
                layer.opacity = icon.opacity
                if side < GoalsViewport.iconDetailSize {
                    layer.fill(Path(ellipseIn: rect), with: .color(icon.color))
                } else {
                    GoalIcon.draw(shape: icon.shape, in: layer, rect: rect, color: icon.color, secondaryColor: icon.secondary,
                                  isSmart: icon.isSmart)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel("\(icons.count) goals, zoomed out. Zoom in to read them.")
    }
}

/// The tree layout's nodes, in the layout's own coordinates: rebuilt only for a new tree revision, animation setting
/// or drawing window, never for the camera alone.
private struct TreeNodes: View, Equatable {
    let tree: GoalTree
    let model: GoalsModel
    let revision: Int
    let animated: Bool
    let positions: [String: CGPoint]
    let dimensions: TreeLayout.Dimensions
    /// The part of the layout to draw; nil draws everything.
    let window: CGRect?
    let open: (String) -> Void
    let addChild: (String) -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.revision == rhs.revision && lhs.animated == rhs.animated && lhs.dimensions == rhs.dimensions && lhs.window == rhs.window
    }

    var body: some View {
        let displays = model.nodeDisplays()
        ZStack(alignment: .topLeading) {
            ForEach(tree.nodes) { node in
                if let at = positions[node.id], let display = displays[node.id],
                   window?.intersects(CGRect(x: at.x, y: at.y, width: dimensions.width, height: dimensions.height)) ?? true {
                    FlowTreeNode(node: node, model: model, display: display, animated: animated,
                                 open: { open(node.id) }, addChild: { addChild(node.id) })
                        .opacity(model.isFaded(node.id) ? 0.35 : 1)
                        .offset(x: at.x, y: at.y)
                }
            }
        }
        // The layout's extent and a node's size beyond it, so the last nodes aren't clipped.
        .frame(width: (positions.values.map(\.x).max() ?? 0) + dimensions.width * 2,
               height: (positions.values.map(\.y).max() ?? 0) + dimensions.height * 2, alignment: .topLeading)
    }
}

/// FlowTreeNode.jsx in tree layout at phone width: the 30 pt icon at the layout's corner, then beside it
/// the name, "Age | Due" and "+ Add …", or the completed date.
/// @web flowTree/FlowTreeNode
struct FlowTreeNode: View {
    let node: GoalTree.Node
    let model: GoalsModel
    let display: GoalsModel.NodeDisplay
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
                .countedAnimatedIcon(animated && node.isSmart)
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
        // The whole node is one button (its React Flow node), as VoiceOver and the parity recipes find it.
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(display.spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
        .accessibilityHint(node.paused ? "Paused" : "")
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
        let meta = display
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
            if let child = meta.addChild {
                Text("+ Add \(child)")
                    .font(Metric.font(size: mobile ? 10 : 11, weight: .bold)).underline()
                    .foregroundStyle(ThemeColor("color-mode-sets"))
                    .padding(.top, Metric.spacing("xs"))
                    .onActivate(perform: addChild)
            }
        }
    }
}

/// Pinch to zoom about the pinch (0.06 to 1.6) and drag to pan, as React Flow does on phones. `label` names the
/// gesture's frame times for the speed tests (FrameMonitor).
@MainActor
func panZoom(_ camera: Binding<HierarchyCanvas.Camera>, start: Binding<HierarchyCanvas.Camera?>, label: String) -> some Gesture {
    func began() -> HierarchyCanvas.Camera {
        if let from = start.wrappedValue { return from }
        FrameMonitor.shared.begin(label)
        start.wrappedValue = camera.wrappedValue
        return camera.wrappedValue
    }
    func ended() {
        guard start.wrappedValue != nil else { return }
        start.wrappedValue = nil
        FrameMonitor.shared.end()
    }
    let pinch = MagnifyGesture()
        .onChanged { value in
            let from = began()
            FrameMonitor.shared.noteZoom()
            let zoom = min(1.6, max(0.06, from.zoom * value.magnification))
            let anchor = value.startLocation
            camera.wrappedValue = .init(zoom: zoom, offset: CGPoint(
                x: anchor.x - (anchor.x - from.offset.x) * zoom / from.zoom,
                y: anchor.y - (anchor.y - from.offset.y) * zoom / from.zoom))
        }
        .onEnded { _ in ended() }
    let pan = DragGesture(minimumDistance: 4)
        .onChanged { value in
            let from = began()
            camera.wrappedValue.offset = CGPoint(x: from.offset.x + value.translation.width, y: from.offset.y + value.translation.height)
        }
        .onEnded { _ in ended() }
    return SimultaneousGesture(pinch, pan)
}
