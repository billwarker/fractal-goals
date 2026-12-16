import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// The Goals page in hierarchy mode, phones' default (pages/FractalGoals.jsx): the options bar over the
/// goal tree, which is drawn as FlowTree.jsx draws it, fitted to the screen and then pinched and panned.
struct GoalsView: View {
    static let openRise: CGFloat = 4 // web: client/src/components/atoms/Modal.module.css scaleIn
    static let openDuration = 0.2 // web: client/src/components/atoms/Modal.module.css scaleIn

    @State var model: GoalsModel
    @Binding var path: [Route]
    @Environment(AppModel.self) private var app
    @Environment(\.viewport) private var viewport
    /// Off for snapshots: the tree is drawn fitted, without gestures.
    var scrolls = true
    /// The goal a link opened the page with.
    var initialGoalId: String?
    /// An optional review note to edit natively when opening the goal.
    var initialReviewNoteId: String?
    /// The goal open in its detail panel.
    @State private var openGoalId: String?
    @State private var openGoalCreating = false
    @State private var openedInitial = false
    /// Mirrors FlowTree.jsx's fade-out -> re-fit -> fade-in transition when scope/mode changes.
    @State private var treeVisible = true
    @State private var scopeTransitionTask: Task<Void, Never>?
    @State private var pendingScopeChanges: [() -> Void] = []

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(model: app.header(rootId: model.rootId), current: .goals, path: $path)
            ZStack(alignment: .topLeading) {
                if let tree = model.tree {
                    Group {
                        if tree.nodes.isEmpty {
                            FGEmptyState(title: "No goals visible")
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            switch model.mode {
                            case .hierarchy:
                                HierarchyCanvas(tree: tree, model: model, interactive: scrolls,
                                                animated: scrolls && app.animatedIcons,
                                                topInset: GoalsOptionsBar.bottom + 12,
                                                open: openGoal, addChild: openAddChild)
                                    .id(tree.nodes.map(\.id))
                            case .tree:
                                TreeCanvas(tree: tree, model: model, interactive: scrolls,
                                           animated: scrolls && app.animatedIcons,
                                           open: openGoal, addChild: openAddChild)
                            }
                        }
                    }
                    .opacity(treeVisible ? 1 : 0)
                } else {
                    FGLoadingState(label: "Loading your goals…", variant: .page).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                GoalsOptionsBar(width: viewport.width, model: model, onScopeChange: applyScopeTransition)
            }
            .clipped()
            .overlay {
                if let goalId = openGoalId {
                    GeometryReader { box in
                        GoalDetailView(model: GoalDetailModel(app: app, rootId: model.rootId, goalId: goalId, goals: model.goals),
                                       activeLineage: model.activeLineage, path: $path,
                                       close: { openGoalId = nil; openGoalCreating = false },
                                       openGoal: { openGoalCreating = false; openGoalId = $0 },
                                       startCreating: openGoalCreating,
                                       initialReviewNoteId: goalId == initialGoalId ? initialReviewNoteId : nil)
                            .padding(.bottom, box.safeAreaInsets.bottom)
                            .frame(width: box.size.width, height: box.size.height + box.safeAreaInsets.bottom, alignment: .top)
                            .background(Palette.appBackground)
                            // One group, so its controls can be told from the same-named ones in the tree behind it.
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("goal-detail")
                            .paritySurface("modal")
                    }
                    .id("\(goalId)-\(openGoalCreating)")
                    // As the web's modal opens (and FGModalHost): fading in as it rises 4pt, not sliding up.
                    .transition(.opacity.combined(with: .offset(y: GoalsView.openRise)))
                }
            }
            .animation(.timingCurve(0.2, 0, 0, 1.2, duration: GoalsView.openDuration), value: openGoalId) // --ease-emphasized
        }
        .ignoresSafeArea(edges: .bottom)
        .gridPaper()
        // Completed goals take the user's colours (Settings → Appearance) and the levels the last sync kept.
        .onChange(of: app.user?["preferences"]) { model.refreshLevels() }
        .onChange(of: app.syncedAt) { model.refreshLevels() }
        // Speed tests: the page's content is on screen (Perf.mark("page") in UITestControl).
        .onChange(of: model.tree != nil, initial: true) { _, ready in
            if ready {
                DispatchQueue.main.async { Perf.finish("page") }
            }
        }
        .onAppear {
            guard !openedInitial, let initialGoalId else { return }
            openedInitial = true
            Perf.mark("goal-detail", "goal-detail")
            openGoalCreating = false
            openGoalId = initialGoalId
        }
        .onDisappear {
            flushPendingScopeChanges()
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private func openGoal(_ id: String) {
        Perf.mark("goal-detail", "goal-detail")
        openGoalCreating = false
        openGoalId = id
    }

    private func openAddChild(_ id: String) {
        openGoalCreating = true
        openGoalId = id
    }

    private func flushPendingScopeChanges() {
        scopeTransitionTask?.cancel()
        scopeTransitionTask = nil
        let changes = pendingScopeChanges
        pendingScopeChanges = []
        for apply in changes { apply() }
        treeVisible = true
    }

    /// Mirrors FractalGoals.jsx `FLOWTREE_SCOPE_TRANSITION_MS` (160ms fade-out, apply + re-fit, 60ms settle, 200ms fade-in).
    private func applyScopeTransition(_ change: @escaping () -> Void) {
        pendingScopeChanges.append(change)
        scopeTransitionTask?.cancel()
        withAnimation(.easeInOut(duration: 0.16)) { treeVisible = false }
        scopeTransitionTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            let changes = pendingScopeChanges
            pendingScopeChanges = []
            for apply in changes { apply() }
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) { treeVisible = true }
        }
    }
}

/// FlowTreeOptionsPane.jsx at phone width (pages/FractalGoals.css): a single box in the top right
/// ("VIEW SETTINGS") that opens the View Settings modal over the goal tree, with any scoped
/// program name on the top left.
/// @web flowTree/FlowTreeOptionsPane
struct GoalsOptionsBar: View {
    let width: CGFloat
    @Bindable var model: GoalsModel
    var onScopeChange: (@escaping () -> Void) -> Void = { $0() }
    @State private var showViewSettings = false
    /// The bar's bottom edge below the canvas top: 20 pt top padding + 32 pt button height.
    static let bottom: CGFloat = 20 + 32

    var body: some View {
        HStack(alignment: .center, spacing: Metric.spacing("sm")) {
            if let scoped = model.scopedProgram {
                Text(scoped.name)
                    .font(Metric.font("xs", weight: .bold))
                    .foregroundStyle(Color(hex: scoped.color))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                showViewSettings = true
            } label: {
                Text("VIEW SETTINGS")
                    .font(Metric.font("2xs", weight: .bold))
                    .tracking(0.88)
                    .foregroundStyle(Palette.textPrimary)
                    .padding(.horizontal, Metric.spacing("sm"))
                    .frame(minHeight: 32)
                    .background(Palette.card.opacity(0.92), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("View Settings")
            .accessibilityHint("Open view settings")
        }
        .frame(width: max(0, width - 40), alignment: .trailing)
        .padding(.top, 20)
        .padding(.horizontal, 20)
        .fgModal(isPresented: $showViewSettings) {
            WebModal(title: "View Settings", usesModalBody: false) {
                VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        FGText("View Mode", size: .xs, tone: .secondary, weight: .medium)
                        FGToggleTabs(
                            items: [(.hierarchy, "Hierarchy"), (.tree, "Tree")],
                            selection: Binding(
                                get: { model.mode },
                                set: { next in
                                    guard next != model.mode else { return }
                                    onScopeChange { model.mode = next }
                                }
                            ),
                            radio: true,
                            icon: { mode in
                                let symbol: ViewModeIcon = mode == .hierarchy ? .hierarchy : .tree
                                return AnyView(
                                    symbol
                                        .stroke(style: StrokeStyle(
                                            lineWidth: 1.8,
                                            lineCap: symbol == .hierarchy ? .square : .round,
                                            lineJoin: symbol == .hierarchy ? .miter : .round
                                        ))
                                        .frame(width: 15, height: 15)
                                )
                            }
                        )
                    }

                    VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                        Toggle("Fade inactive branches", isOn: $model.settings.fadeInactiveBranches)
                            .toggleStyle(.fgCheckbox)
                        Toggle("Hide inactive goals", isOn: Binding(
                            get: { model.settings.hideInactiveGoals },
                            set: { next in onScopeChange { model.settings.hideInactiveGoals = next } }
                        ))
                        .toggleStyle(.fgCheckbox)
                        Toggle("Hide completed goals", isOn: Binding(
                            get: { model.settings.hideCompletedGoals },
                            set: { next in onScopeChange { model.settings.hideCompletedGoals = next } }
                        ))
                        .toggleStyle(.fgCheckbox)
                    }

                    if !model.activePrograms.isEmpty {
                        Divider().overlay(Palette.border)
                        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                            ForEach(model.activePrograms) { program in
                                let isScoped = model.scopedProgramId == program.id
                                Toggle(isOn: Binding(
                                    get: { isScoped },
                                    set: { next in
                                        let target = next ? program.id : nil
                                        guard target != model.scopedProgramId else { return }
                                        onScopeChange { model.scopedProgramId = target }
                                    }
                                )) {
                                    Text("Scope to \(program.name)")
                                        .font(Metric.font("sm", weight: .bold))
                                        .foregroundStyle(Color(hex: program.color))
                                }
                                .toggleStyle(.fgCheckbox)
                            }
                        }
                    }
                }
                .font(Metric.font("sm"))
            }
        }
    }
}

/// The toggles' icons, from FlowTreeOptionsPane.jsx's 24-unit SVGs.
enum ViewModeIcon: Shape {
    case hierarchy, tree

    func path(in rect: CGRect) -> Path {
        let lines: [(CGFloat, CGFloat, CGFloat, CGFloat)] = switch self {
        case .hierarchy: [(7, 3, 7, 21), (7, 8, 17, 8), (7, 14, 16, 14), (16, 14, 16, 19), (16, 19, 21, 19)]
        case .tree: [(11, 3, 11, 9), (11, 9, 5, 15), (11, 9, 16, 14), (16, 14, 21, 19), (16, 14, 11, 19)]
        }
        let scale = min(rect.width, rect.height) / 24
        var path = Path()
        for (x1, y1, x2, y2) in lines {
            path.move(to: CGPoint(x: rect.minX + x1 * scale, y: rect.minY + y1 * scale))
            path.addLine(to: CGPoint(x: rect.minX + x2 * scale, y: rect.minY + y2 * scale))
        }
        return path
    }
}

/// FlowTree.jsx in hierarchy layout: goals at flowTreeLayout.js positions joined by step connectors.
/// The view starts fitted to what is drawn (flowTreeViewport.js `fitViewportToDrawn`), at most full
/// size and at least 0.22, below the options bar; then pinch zooms (0.06 to 1.6) and drag pans.
/// The hierarchy's node frames, gathered in one pass (HierarchyCanvas fits to them).
private struct HierarchyNodeFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, next in next }
    }
}

struct HierarchyCanvas: View {
    let tree: GoalTree
    let model: GoalsModel
    let interactive: Bool
    var animated = false
    let topInset: CGFloat
    let open: (String) -> Void
    var addChild: (String) -> Void = { _ in }
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.viewport) private var viewport
    @State private var camera = Camera()
    @State private var drawn: [String: CGRect] = [:]
    @State private var fittedTo: CGSize?
    @State private var gestureStart: Camera?

    struct Camera: Equatable {
        var zoom: CGFloat = 1
        var offset: CGPoint = .zero
    }

    private typealias Layout = GoalTree.HierarchyLayout
    private var dark: Bool { scheme == .dark }

    var body: some View {
        GeometryReader { box in
            ZStack(alignment: .topLeading) {
                connectors(in: box.size)
                content
                    .scaleEffect(camera.zoom, anchor: .topLeading)
                    .offset(x: camera.offset.x, y: camera.offset.y)
            }
            .opacity(interactive && fittedTo == nil ? 0 : 1)
            .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(interactive ? panZoom($camera, start: $gestureStart) : nil)
            .onChange(of: drawn) { fit(box.size, bottomSafeArea: box.safeAreaInsets.bottom) }
            .onChange(of: box.size) { fit(box.size, bottomSafeArea: box.safeAreaInsets.bottom, force: true) }
        }
    }

    // MARK: Drawing, in the layout's own coordinates

    private var flowSize: CGSize {
        let last = tree.nodes.map { Layout.position($0) }
        return CGSize(width: (last.map(\.x).max() ?? 0) + 400, height: (last.map(\.y).max() ?? 0) + Layout.rowHeight)
    }

    private var content: some View {
        ZStack(alignment: .topLeading) {
            ForEach(tree.nodes) { node in
                let at = Layout.position(node)
                HierarchyNode(node: node, model: model, animated: animated, open: { open(node.id) }, addChild: { addChild(node.id) })
                    .opacity(model.isFaded(node.id) ? 0.35 : 1)
                    .background {
                        GeometryReader { frame in
                            Color.clear.preference(key: HierarchyNodeFrames.self, value: [node.id: frame.frame(in: .named("flow"))])
                        }
                    }
                    .offset(x: at.x, y: at.y)
            }
        }
        .frame(width: flowSize.width, height: flowSize.height, alignment: .topLeading)
        .coordinateSpace(.named("flow"))
        // Every node's frame at once, after layout: one update, not one per node (300 on a large tree).
        .onPreferenceChange(HierarchyNodeFrames.self) { frames in
            if frames != drawn { drawn = frames }
        }
    }

    /// Screen-space, pixel-snapped connectors grouped by visual layer so shared trunks never stack
    /// multiple glows or get overwritten by thinner plain edges, and the Canvas stays viewport-sized.
    private func connectors(in size: CGSize) -> some View {
        let byId = Dictionary(uniqueKeysWithValues: tree.nodes.map { ($0.id, $0) })
        let completed = Color(hex: model.levels.completedColor(dark: dark))
        let activeLine = ThemeColor("color-active-branch-line").color(dark: dark)
        let plainLine = ThemeColor("color-connection-line").color(dark: dark)
        // --flowtree-glow-strength: glows read as light on dark; the light theme draws crisp lines.
        let glow = dark ? 1.0 : 0.25
        let scale = max(displayScale, 1)
        let zoom = camera.zoom
        let offset = camera.offset

        return Canvas { context, _ in
            func snap(_ value: CGFloat) -> CGFloat {
                (value * scale).rounded() / scale
            }
            func screen(_ p: (x: Double, y: Double)) -> CGPoint {
                CGPoint(x: snap(CGFloat(p.x) * zoom + offset.x),
                        y: snap(CGFloat(p.y) * zoom + offset.y))
            }
            func strokeWidth(_ base: Double) -> CGFloat {
                max(1 / scale, (CGFloat(base) * zoom * scale).rounded() / scale)
            }

            // Bucket edges into drawing layers (plain -> completed -> active), deduplicating each parent's
            // shared trunk segment within a layer so vertical trunks are stroked once with uniform width.
            enum LayerKey: Hashable {
                case plain(faded: Bool)
                case completed(faded: Bool)
                case active(completedColor: Bool, completedEdge: Bool)
            }

            var grouped: [LayerKey: [GoalTree.Edge]] = [:]
            for edge in tree.edges {
                let style = tree.style(edge, activeLineage: model.activeLineage)
                let key: LayerKey = switch style {
                case .plain: .plain(faded: model.isFaded(edge.childId))
                case .completed: .completed(faded: model.isFaded(edge.childId))
                case .active(let cc, let ce): .active(completedColor: cc, completedEdge: ce)
                }
                grouped[key, default: []].append(edge)
            }

            func buildPath(for edges: [GoalTree.Edge]) -> Path {
                var byParent: [String: [GoalTree.Node]] = [:]
                for edge in edges {
                    guard byId[edge.parentId] != nil, let child = byId[edge.childId] else { continue }
                    byParent[edge.parentId, default: []].append(child)
                }
                var path = Path()
                for (parentId, children) in byParent {
                    guard let parent = byId[parentId], !children.isEmpty else { continue }
                    let from = Layout.handle(parent)
                    let elbowX = children.map { min(from.x, Layout.handle($0).x) - 20 }.min() ?? (from.x - 20)
                    let minY = min(from.y, children.map { Layout.handle($0).y }.min() ?? from.y)
                    let maxY = max(from.y, children.map { Layout.handle($0).y }.max() ?? from.y)

                    let pFrom = screen(from)
                    let pElbowFrom = screen((elbowX, from.y))
                    let pTrunkTop = screen((elbowX, minY))
                    let pTrunkBottom = screen((elbowX, maxY))

                    // Parent stub + single unified vertical trunk
                    path.move(to: pFrom)
                    path.addLine(to: pElbowFrom)
                    path.move(to: pTrunkTop)
                    path.addLine(to: pTrunkBottom)

                    // Horizontal branch to each child
                    for child in children {
                        let to = Layout.handle(child)
                        path.move(to: screen((elbowX, to.y)))
                        path.addLine(to: screen(to))
                    }
                }
                return path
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
                guard let edges = grouped[key], !edges.isEmpty else { continue }
                let path = buildPath(for: edges)
                switch key {
                case .plain(let faded):
                    var layer = context
                    if faded { layer.opacity = 0.3 }
                    let stroke = StrokeStyle(lineWidth: strokeWidth(GoalTree.EdgeStyle.plain.width), lineCap: .square, lineJoin: .miter)
                    layer.stroke(path, with: .color(plainLine), style: stroke)
                case .completed(let faded):
                    var layer = context
                    if faded { layer.opacity = 0.3 }
                    let stroke = StrokeStyle(lineWidth: strokeWidth(GoalTree.EdgeStyle.completed.width), lineCap: .square, lineJoin: .miter)
                    layer.stroke(path, with: .color(completed), style: stroke)
                case .active(let completedColor, let completedEdge):
                    let color = completedColor ? completed : activeLine
                    let width = GoalTree.EdgeStyle.active(completedColor: completedColor, completedEdge: completedEdge).width
                    let stroke = StrokeStyle(lineWidth: strokeWidth(width), lineCap: .square, lineJoin: .miter)
                    var glowing = context
                    glowing.addFilter(.shadow(color: color.opacity(0.55 * glow), radius: 2 * zoom))
                    glowing.addFilter(.shadow(color: color.opacity(0.24 * glow), radius: 7 * zoom))
                    glowing.opacity = 0.88
                    glowing.stroke(path, with: .color(color), style: stroke)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    // MARK: The view

    /// Fits once per size/node-set, when every current node has been measured.
    private func fit(_ size: CGSize, bottomSafeArea: CGFloat = 0, force: Bool = false) {
        let currentIds = Set(tree.nodes.map(\.id))
        let currentFrames = drawn.filter { currentIds.contains($0.key) }
        guard size.width > 0, !tree.nodes.isEmpty, currentFrames.count == tree.nodes.count, force || fittedTo != size else { return }
        var bounds = currentFrames.values.reduce(CGRect.null) { $0.union($1) }
        let byId = Dictionary(uniqueKeysWithValues: tree.nodes.map { ($0.id, $0) })
        for edge in tree.edges {
            guard let parent = byId[edge.parentId], let child = byId[edge.childId] else { continue }
            for point in Layout.connector(from: parent, to: child) {
                bounds = bounds.union(CGRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2))
            }
        }
        guard !bounds.isNull else { return }
        let insets = (top: topInset, right: 16.0, bottom: max(36.0, bottomSafeArea + 16.0), left: 16.0)
        let area = CGSize(width: max(size.width - insets.left - insets.right, 1),
                          height: max(size.height - insets.top - insets.bottom, 1))
        let zoom = min(1, max(0.22, min(area.width / bounds.width, area.height / bounds.height)))
        camera = Camera(zoom: zoom, offset: CGPoint(
            x: insets.left + (area.width - bounds.width * zoom) / 2 - bounds.minX * zoom,
            y: insets.top + max(0, (area.height - bounds.height * zoom) / 2) - bounds.minY * zoom))
        fittedTo = size
    }
}

/// FlowTreeNode.jsx in hierarchy layout at phone width (FlowTree.module.css): the 22 pt level icon, then
/// the name (two lines at most) over "Age | Due" and "+ Add …", or the completed date.
struct HierarchyNode: View {
    let node: GoalTree.Node
    let model: GoalsModel
    var animated = false
    let open: () -> Void
    var addChild: () -> Void = {}
    @Environment(\.colorScheme) private var scheme
    @Environment(\.viewport) private var viewport

    private var dark: Bool { scheme == .dark }

    var body: some View {
        let levels = model.levels
        let color = node.completed ? levels.completedColor(dark: dark) : levels.color(for: node.goal, dark: dark)
        let secondary = node.completed ? levels.completedSecondaryColor(dark: dark) : levels.secondaryColor(for: node.goal, dark: dark)
        let mobile = viewport.isMobile
        let ultimate = node.type == "UltimateGoal"
        HStack(alignment: .top, spacing: Metric.spacing("sm")) {
            GoalIcon(shape: levels.icon(for: node.goal), color: Color(hex: color), secondaryColor: Color(hex: secondary),
                     isSmart: node.isSmart, size: GoalTree.HierarchyLayout.iconSize, animated: animated, reduced: true)
                .shadow(color: node.completed ? Color(hex: color).opacity(0.6) : .clear, radius: 3)
                .frame(width: 22, height: 22)
                .overlay(alignment: .leading) { stepNumber }
                .onActivate(perform: open)
            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                Text(node.name)
                    .font(Metric.font(size: mobile ? (ultimate ? 13 : 12) : 13, weight: .bold))
                    .lineSpacing(mobile ? 2.4 : 2.9)
                    .lineLimit(2)
                    .foregroundStyle(node.completed ? AnyShapeStyle(Color(hex: color)) : AnyShapeStyle(Palette.textPrimary))
                    .opacity(node.paused ? 0.6 : 1)
                    .onActivate(perform: open)
                meta(color: color)
            }
        }
        .padding(.vertical, Metric.spacing("xs"))
        // .nodeContainerHierarchy: min(72vw, 270px) on phones, min(58vw, 340px) wider.
        .frame(width: mobile ? min(viewport.vw(72), 270) : min(viewport.vw(58), 340), alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spokenLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
        .accessibilityHint(node.paused ? "Paused" : "")
    }

    private var spokenLabel: String {
        let m = model.meta(node)
        var parts = [node.name]
        if let completed = m.completed {
            parts.append(completed)
        } else {
            if let age = m.age { parts.append(age) }
            if let due = m.due { parts.append("Due: \(due.label) \(due.description)") }
            if !node.completed, let child = GoalTree.childTypeName(for: node.type) {
                parts.append("+ Add \(child)")
            }
        }
        return parts.joined(separator: " ")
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
                .offset(x: -22)
                .accessibilityLabel("Step \(step) in sequence")
        }
    }

    @ViewBuilder private func meta(color: String) -> some View {
        let meta = model.meta(node)
        if let completed = meta.completed {
            Text(completed).font(Metric.font("xs", weight: .bold)).foregroundStyle(Color(hex: color))
        } else {
            HStack(spacing: 5) {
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
                if !node.completed, let child = GoalTree.childTypeName(for: node.type) {
                    Text("+ Add \(child)")
                        .fontWeight(.bold).underline()
                        .foregroundStyle(ThemeColor("color-mode-sets"))
                        .onActivate(perform: addChild)
                }
            }
            .font(Metric.font(size: 10))
            .foregroundStyle(Palette.textSecondary)
            .lineLimit(1)
        }
    }
}
