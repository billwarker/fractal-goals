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
                        if let empty = model.emptyState {
                            FGEmptyState(title: empty.title, description: empty.description)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            switch model.mode {
                            case .hierarchy:
                                HierarchyCanvas(tree: tree, model: model, interactive: scrolls,
                                                animated: scrolls && app.animatedIcons,
                                                topInset: GoalsOptionsBar.bottom + 12,
                                                open: openGoal, addChild: openAddChild)
                                    // A new set of goals is measured and fitted afresh.
                                    .id(model.layoutRevision)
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
                            .toggleStyle(.fgCheckboxRow)
                        Toggle("Hide inactive goals", isOn: Binding(
                            get: { model.settings.hideInactiveGoals },
                            set: { next in onScopeChange { model.settings.hideInactiveGoals = next } }
                        ))
                        .toggleStyle(.fgCheckboxRow)
                        Toggle("Hide completed goals", isOn: Binding(
                            get: { model.settings.hideCompletedGoals },
                            set: { next in onScopeChange { model.settings.hideCompletedGoals = next } }
                        ))
                        .toggleStyle(.fgCheckboxRow)
                    }

                    if !model.activePrograms.isEmpty {
                        // .flowtree-view-settings-divider: a border, then the section's sm padding above its rows.
                        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                            Divider().overlay(Palette.border)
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
                                    // .flowtree-program-scope-label: the checkbox's own type, bold, in the program's colour.
                                    Text("Scope to \(program.name)")
                                        .fontWeight(.bold)
                                        .foregroundStyle(Color(hex: program.color))
                                }
                                .toggleStyle(.fgCheckboxRow)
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
/// The view starts fitted to what is drawn (flowTreeViewport.js `fitViewportToDrawn`, the drawn extent worked out
/// by HierarchyDrawnBounds), at most full size and at least 0.22, below the options bar; then pinch zooms (0.06 to 1.6)
/// and drag pans.
///
/// A pan or zoom changes only the camera: the edges redraw (in screen space), and the nodes move as one layer
/// without being rebuilt. The nodes layer is rebuilt only for a new tree, or when the view has moved far enough
/// that other nodes come near the screen (GoalsViewport); nodes further off aren't drawn at all.
struct HierarchyCanvas: View {
    let tree: GoalTree
    let model: GoalsModel
    let interactive: Bool
    var animated = false
    let topInset: CGFloat
    let open: (String) -> Void
    var addChild: (String) -> Void = { _ in }
    @Environment(\.colorScheme) private var scheme
    @Environment(\.viewport) private var viewport
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var camera = Camera()
    @State private var fittedTo: CGSize?
    @State private var gestureStart: Camera?

    struct Camera: Equatable {
        var zoom: CGFloat = 1
        var offset: CGPoint = .zero
    }

    private var dark: Bool { scheme == .dark }

    var body: some View {
        GeometryReader { box in
            // Until the first fit lands, draw as it will (so the first frame is already fitted, nothing to measure).
            let camera = fittedTo == nil ? fit(box.size) ?? self.camera : self.camera
            let width = HierarchyNode.width(viewport)
            ZStack(alignment: .topLeading) {
                GoalEdgesCanvas(edges: model.hierarchyEdges(), camera: camera,
                                completedColor: Color(hex: model.levels.completedColor(dark: dark)))
                HierarchyNodes(tree: tree, model: model, revision: model.revision, animated: animated, width: width,
                               window: GoalsViewport.window(zoom: camera.zoom, offset: camera.offset, size: box.size,
                                                            within: model.hierarchyExtent(nodeWidth: width)),
                               open: open, addChild: addChild)
                    .equatable()
                    .scaleEffect(camera.zoom, anchor: .topLeading)
                    .offset(x: camera.offset.x, y: camera.offset.y)
            }
            .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(interactive ? panZoom($camera, start: $gestureStart, label: "goals.hierarchy") : nil)
            .onAppear { refit(box.size) }
            .onChange(of: box.size) { refit(box.size) }
        }
    }

    private func refit(_ size: CGSize) {
        guard let fitted = fit(size) else { return }
        camera = fitted
        fittedTo = size
    }

    /// FlowTree.jsx's fit: `fitViewportToDrawn` with insets `{top: options + 12, right: 16, bottom: 24, left: 16}`.
    private func fit(_ size: CGSize) -> Camera? {
        guard size.width > 0, !tree.nodes.isEmpty else { return nil }
        let bounds = model.hierarchyDrawnBounds(key: "\(HierarchyNode.width(viewport))|\(dynamicTypeSize)") {
            HierarchyDrawnBounds(nodeWidth: HierarchyNode.width(viewport), mobile: viewport.isMobile, dynamicTypeSize: dynamicTypeSize)
                .bounds(tree, displays: model.nodeDisplays(), edges: model.hierarchyEdges().bounds)
        }
        guard !bounds.isNull, bounds.width > 0, bounds.height > 0 else { return nil }
        let insets = (top: topInset, right: 16.0, bottom: 24.0, left: 16.0)
        let area = CGSize(width: max(size.width - insets.left - insets.right, 1),
                          height: max(size.height - insets.top - insets.bottom, 1))
        let zoom = min(1, max(0.22, min(area.width / bounds.width, area.height / bounds.height)))
        return Camera(zoom: zoom, offset: CGPoint(
            x: insets.left + (area.width - bounds.width * zoom) / 2 - bounds.minX * zoom,
            y: insets.top + max(0, (area.height - bounds.height * zoom) / 2) - bounds.minY * zoom))
    }
}

/// The hierarchy's nodes, in the layout's own coordinates. Equal (and so not rebuilt) while the tree's revision,
/// the icons' animation, the node width and the drawing window stay the same, whatever the camera does.
private struct HierarchyNodes: View, Equatable {
    let tree: GoalTree
    let model: GoalsModel
    let revision: Int
    let animated: Bool
    let width: CGFloat
    /// The part of the layout to draw; nil draws everything.
    let window: CGRect?
    let open: (String) -> Void
    let addChild: (String) -> Void

    private typealias Layout = GoalTree.HierarchyLayout

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.revision == rhs.revision && lhs.animated == rhs.animated && lhs.width == rhs.width && lhs.window == rhs.window
    }

    var body: some View {
        let displays = model.nodeDisplays()
        let extent = model.hierarchyExtent(nodeWidth: width)
        ZStack(alignment: .topLeading) {
            ForEach(tree.nodes) { node in
                let at = Layout.position(node)
                if window?.intersects(CGRect(x: at.x - Layout.indent, y: at.y, width: width + Layout.indent, height: Layout.rowHeight)) ?? true,
                   let display = displays[node.id] {
                    HierarchyNode(node: node, model: model, display: display, animated: animated,
                                  open: { open(node.id) }, addChild: { addChild(node.id) })
                        .opacity(model.isFaded(node.id) ? 0.35 : 1)
                        .offset(x: at.x, y: at.y)
                }
            }
        }
        .frame(width: extent.width, height: extent.height, alignment: .topLeading)
    }
}

/// FlowTreeNode.jsx in hierarchy layout at phone width (FlowTree.module.css): the 22 pt level icon, then
/// the name (two lines at most) over "Age | Due" and "+ Add …", or the completed date. The whole node is one
/// button (its React Flow node), as VoiceOver and the parity recipes find it.
struct HierarchyNode: View {
    let node: GoalTree.Node
    let model: GoalsModel
    let display: GoalsModel.NodeDisplay
    var animated = false
    let open: () -> Void
    var addChild: () -> Void = {}
    @Environment(\.colorScheme) private var scheme
    @Environment(\.viewport) private var viewport

    private var dark: Bool { scheme == .dark }

    /// .nodeContainerHierarchy: min(72vw, 270px) on phones, min(58vw, 340px) wider.
    static func width(_ viewport: Viewport) -> CGFloat {
        viewport.isMobile ? min(viewport.vw(72), 270) : min(viewport.vw(58), 340)
    }

    // The node's type and spacing, shared with HierarchyDrawnBounds, which measures the text without drawing it.
    /// .nodeLabelHierarchy: 12px (the ultimate goal 13) on phones, 13 wider, bold, two lines at most.
    static func nameSize(mobile: Bool, ultimate: Bool) -> Double { mobile ? (ultimate ? 13 : 12) : 13 }
    static func nameLineSpacing(mobile: Bool) -> Double { mobile ? 2.4 : 2.9 }
    static let nameLines = 2
    /// .hierarchyMetaRow: 10px, the age and due date then "+ Add …", a little apart.
    static var metaSize: Double { 10 }
    static var metaGap: CGFloat { 5 }
    static var separatorPadding: CGFloat { 6 }

    var body: some View {
        let levels = model.levels
        let color = node.completed ? levels.completedColor(dark: dark) : levels.color(for: node.goal, dark: dark)
        let secondary = node.completed ? levels.completedSecondaryColor(dark: dark) : levels.secondaryColor(for: node.goal, dark: dark)
        let mobile = viewport.isMobile
        let ultimate = node.type == "UltimateGoal"
        HStack(alignment: .top, spacing: Metric.spacing("sm")) {
            GoalIcon(shape: levels.icon(for: node.goal), color: Color(hex: color), secondaryColor: Color(hex: secondary),
                     isSmart: node.isSmart, size: GoalTree.HierarchyLayout.iconSize, animated: animated, reduced: true)
                .countedAnimatedIcon(animated && node.isSmart)
                .shadow(color: node.completed ? Color(hex: color).opacity(0.6) : .clear, radius: 3)
                .frame(width: 22, height: 22)
                .overlay(alignment: .leading) { stepNumber }
                .onActivate(perform: open)
            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                Text(node.name)
                    .font(Metric.font(size: Self.nameSize(mobile: mobile, ultimate: ultimate), weight: .bold))
                    .lineSpacing(Self.nameLineSpacing(mobile: mobile))
                    .lineLimit(Self.nameLines)
                    .foregroundStyle(node.completed ? AnyShapeStyle(Color(hex: color)) : AnyShapeStyle(Palette.textPrimary))
                    .opacity(node.paused ? 0.6 : 1)
                    .onActivate(perform: open)
                meta(color: color)
            }
        }
        .padding(.vertical, Metric.spacing("xs"))
        .frame(width: Self.width(viewport), alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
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
                .offset(x: -22)
                .accessibilityLabel("Step \(step) in sequence")
        }
    }

    @ViewBuilder private func meta(color: String) -> some View {
        let meta = display
        if let completed = meta.completed {
            Text(completed).font(Metric.font("xs", weight: .bold)).foregroundStyle(Color(hex: color))
        } else {
            HStack(spacing: Self.metaGap) {
                HStack(spacing: 0) {
                    if let age = meta.age { Text(age) }
                    if meta.age != nil, meta.due != nil { Text("|").padding(.horizontal, Self.separatorPadding) }
                    if let due = meta.due {
                        Text("Due: \(due.label)")
                            .fontWeight(.bold).monospacedDigit()
                            .foregroundStyle(due.tone == .overdue ? Palette.danger : due.tone == .soon ? Palette.warning : Palette.success)
                            .accessibilityLabel("Due: \(due.label) \(due.description)")
                    }
                }
                if let child = meta.addChild {
                    Text("+ Add \(child)")
                        .fontWeight(.bold).underline()
                        .foregroundStyle(ThemeColor("color-mode-sets"))
                        .onActivate(perform: addChild)
                }
            }
            .font(Metric.font(size: Self.metaSize))
            .foregroundStyle(Palette.textSecondary)
            .lineLimit(1)
        }
    }
}
