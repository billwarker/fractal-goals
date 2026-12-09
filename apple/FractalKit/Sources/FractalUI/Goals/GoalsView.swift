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

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(model: app.header(rootId: model.rootId), current: .goals, path: $path)
            ZStack(alignment: .topLeading) {
                if let tree = model.tree {
                    switch model.mode {
                    case .hierarchy:
                        HierarchyCanvas(tree: tree, model: model, interactive: scrolls,
                                        topInset: GoalsOptionsBar.bottom + 12,
                                        open: openGoal, addChild: openAddChild)
                    case .tree:
                        TreeCanvas(tree: tree, model: model, interactive: scrolls,
                                   open: openGoal, addChild: openAddChild)
                    }
                } else {
                    FGLoadingState(label: "Loading your goals…", variant: .page).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                GoalsOptionsBar(width: viewport.width, model: model)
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
}

/// FlowTreeOptionsPane.jsx at phone width (pages/FractalGoals.css): "HIERARCHY VIEW" / "TREE VIEW",
/// Hierarchy and Tree toggles, and the native expand/collapse panel with view options, program scoping,
/// and saved surface layouts.
/// @web flowTree/FlowTreeOptionsPane
struct GoalsOptionsBar: View {
    let width: CGFloat
    @Bindable var model: GoalsModel
    @State private var expanded = false
    @State private var namingSurface = false
    @State private var surfaceName = ""
    @State private var surfaceError: String?
    /// The bar's bottom edge below the canvas top: 20 pt in, 40 pt tall at 0.94.
    static let bottom: CGFloat = 20 + 40 * 0.94

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            if let scoped = model.scopedProgram {
                Text(scoped.name)
                    .font(Metric.font("2xs", weight: .bold))
                    .foregroundStyle(Color(hex: scoped.color))
                    .padding(.horizontal, Metric.spacing("sm")).padding(.vertical, 3)
                    .background(Color(hex: scoped.color).opacity(0.14), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Color(hex: scoped.color).opacity(0.45), lineWidth: 1))
            }
            HStack(alignment: .bottom, spacing: 20) {
                Text(model.mode == .hierarchy ? "HIERARCHY VIEW" : "TREE VIEW")
                    .font(Metric.font("2xs", weight: .bold))
                    .tracking(0.88)
                    .foregroundStyle(Palette.textPrimary.opacity(0.78))
                    .frame(minWidth: 100, maxWidth: .infinity, alignment: .leading)
                    .frame(height: 20)
                HStack(alignment: .bottom, spacing: 20) {
                    HStack(alignment: .bottom, spacing: Metric.spacing("sm")) {
                        toggle(ViewModeIcon.hierarchy, label: "Hierarchy", active: model.mode == .hierarchy) { model.mode = .hierarchy }
                        toggle(ViewModeIcon.tree, label: "Tree", active: model.mode == .tree) { model.mode = .tree }
                    }
                    Button { withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() } } label: {
                        Text(expanded ? "−" : "+")
                            .font(Metric.font("sm"))
                            .foregroundStyle(Palette.textPrimary.opacity(0.72))
                            .frame(width: 32, height: 32, alignment: .bottom)
                            .overlay(alignment: .bottom) { Rectangle().fill(Palette.textPrimary.opacity(0.58)).frame(height: 1) }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(expanded ? "Minimize tree view options" : "Expand tree view options")
                }
            }
            if expanded {
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    Toggle("Fade inactive branches", isOn: $model.settings.fadeInactiveBranches)
                        .toggleStyle(CheckboxStyle())
                    Toggle("Hide inactive goals", isOn: $model.settings.hideInactiveGoals)
                        .toggleStyle(CheckboxStyle())
                    Toggle("Hide completed goals", isOn: $model.settings.hideCompletedGoals)
                        .toggleStyle(CheckboxStyle())
                    if !model.activePrograms.isEmpty {
                        Divider().overlay(Palette.border)
                        ForEach(model.activePrograms) { program in
                            let isScoped = model.scopedProgramId == program.id
                            Toggle(isOn: Binding(get: { isScoped }, set: { model.scopedProgramId = $0 ? program.id : nil })) {
                                Text("Scope to \(program.name)")
                                    .font(Metric.font("xs", weight: .semibold))
                                    .foregroundStyle(Color(hex: program.color))
                            }
                            .toggleStyle(CheckboxStyle())
                        }
                    }
                    Divider().overlay(Palette.border)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: Metric.spacing("sm")) {
                            Menu {
                                Button("Default") { model.selectSurface(nil) }
                                ForEach(model.surfaces) { surface in
                                    Button("\(surface.name)\(surface.isDefault ? " (default)" : "")") {
                                        model.selectSurface(surface.id)
                                    }
                                }
                            } label: {
                                HStack(spacing: Metric.spacing("xs")) {
                                    Text(model.surfaces.first { $0.id == model.activeSurfaceId }?.name ?? "Default layout")
                                        .font(Metric.font("xs", weight: .medium))
                                        .foregroundStyle(Palette.textPrimary)
                                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 10)).foregroundStyle(Palette.textMuted)
                                }
                                .padding(.horizontal, Metric.spacing("sm")).padding(.vertical, 5)
                                .background(Palette.appBackground, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border))
                            }
                            Button("Save layout") { namingSurface.toggle() }
                                .font(Metric.font("2xs", weight: .semibold))
                                .foregroundStyle(Palette.brand)
                            if let active = model.activeSurfaceId {
                                Button {
                                    Task { try? await model.deleteSurface(active) }
                                } label: {
                                    Image(systemName: "trash").font(.system(size: 11)).foregroundStyle(Palette.danger)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Delete layout")
                            }
                        }
                        if namingSurface {
                            HStack(spacing: 6) {
                                TextField("Layout name", text: $surfaceName)
                                    .font(Metric.font("xs"))
                                    .padding(.horizontal, Metric.spacing("sm")).padding(.vertical, 5)
                                    .background(Palette.appBackground, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border))
                                Button("Save") {
                                    let trimmed = surfaceName.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !trimmed.isEmpty else { return }
                                    Task {
                                        do {
                                            try await model.saveSurface(name: trimmed)
                                            surfaceName = ""; namingSurface = false; surfaceError = nil
                                        } catch {
                                            surfaceError = error.localizedDescription
                                        }
                                    }
                                }
                                .font(Metric.font("2xs", weight: .bold))
                                .foregroundStyle(Palette.brand)
                            }
                        }
                        if let surfaceError {
                            Text(surfaceError).font(Metric.font("2xs")).foregroundStyle(Palette.danger)
                        }
                    }
                }
                .font(Metric.font("xs"))
                .padding(Metric.spacing("md"))
                .background(Palette.card.opacity(0.96), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border))
            }
        }
        .frame(width: min(320, width - 40), alignment: .bottomLeading)
        .frame(minHeight: 40, alignment: .bottom)
        .scaleEffect(0.94, anchor: .topLeading)
        .padding(.top, 20)
        .padding(.leading, 20)
    }

    private func toggle(_ icon: ViewModeIcon, label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            icon
                .stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: icon == .hierarchy ? .square : .round,
                                           lineJoin: icon == .hierarchy ? .miter : .round))
                .frame(width: 16, height: 16)
                .foregroundStyle(active ? AnyShapeStyle(Palette.textPrimary) : AnyShapeStyle(Palette.textPrimary.opacity(0.66)))
                .frame(width: 32, height: 32, alignment: .bottom)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(active ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(.clear)).frame(height: 1)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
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
    let topInset: CGFloat
    let open: (String) -> Void
    var addChild: (String) -> Void = { _ in }
    @Environment(\.colorScheme) private var scheme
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
            content
                .scaleEffect(camera.zoom, anchor: .topLeading)
                .offset(x: camera.offset.x, y: camera.offset.y)
                .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
                .contentShape(Rectangle())
                .gesture(interactive ? panZoom($camera, start: $gestureStart) : nil)
                .onChange(of: drawn) { fit(box.size) }
                .onChange(of: box.size) { fit(box.size, force: true) }
        }
    }

    // MARK: Drawing, in the layout's own coordinates

    private var flowSize: CGSize {
        let last = tree.nodes.map { Layout.position($0) }
        return CGSize(width: (last.map(\.x).max() ?? 0) + 400, height: (last.map(\.y).max() ?? 0) + Layout.rowHeight)
    }

    private var content: some View {
        ZStack(alignment: .topLeading) {
            connectors
            ForEach(tree.nodes) { node in
                let at = Layout.position(node)
                HierarchyNode(node: node, model: model, open: { open(node.id) }, addChild: { addChild(node.id) })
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

    private var connectors: some View {
        let byId = Dictionary(uniqueKeysWithValues: tree.nodes.map { ($0.id, $0) })
        let completed = Color(hex: model.levels.completedColor(dark: dark))
        let activeLine = ThemeColor("color-active-branch-line").color(dark: dark)
        let plainLine = ThemeColor("color-connection-line").color(dark: dark)
        // --flowtree-glow-strength: glows read as light on dark; the light theme draws crisp lines.
        let glow = dark ? 1.0 : 0.25
        // In tree order, as React Flow draws them: a later branch's line lies over an earlier one's.
        return Canvas { context, _ in
            for edge in tree.edges {
                guard let parent = byId[edge.parentId], let child = byId[edge.childId] else { continue }
                let points = Layout.connector(from: parent, to: child)
                var line = Path()
                line.addLines(points.map { CGPoint(x: $0.x, y: $0.y) })
                let style = tree.style(edge, activeLineage: model.activeLineage)
                let stroke = StrokeStyle(lineWidth: style.width, lineCap: .square, lineJoin: .miter)
                switch style {
                case .plain:
                    var faded = context
                    if model.isFaded(edge.childId) { faded.opacity = 0.3 }
                    faded.stroke(line, with: .color(plainLine), style: stroke)
                case .completed:
                    var faded = context
                    if model.isFaded(edge.childId) { faded.opacity = 0.3 }
                    faded.stroke(line, with: .color(completed), style: stroke)
                case .active(let completedColor, _):
                    let color = completedColor ? completed : activeLine
                    var glowing = context
                    glowing.addFilter(.shadow(color: color.opacity(0.55 * glow), radius: 2))
                    glowing.addFilter(.shadow(color: color.opacity(0.24 * glow), radius: 7))
                    glowing.opacity = 0.88
                    glowing.stroke(line, with: .color(color), style: stroke)
                }
            }
        }
        .frame(width: flowSize.width, height: flowSize.height)
        .allowsHitTesting(false)
    }

    // MARK: The view

    /// Fits once per size, when every node has been measured.
    private func fit(_ size: CGSize, force: Bool = false) {
        guard size.width > 0, drawn.count == tree.nodes.count, force || fittedTo != size else { return }
        var bounds = drawn.values.reduce(CGRect.null) { $0.union($1) }
        let byId = Dictionary(uniqueKeysWithValues: tree.nodes.map { ($0.id, $0) })
        for edge in tree.edges {
            guard let parent = byId[edge.parentId], let child = byId[edge.childId] else { continue }
            for point in Layout.connector(from: parent, to: child) {
                bounds = bounds.union(CGRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2))
            }
        }
        guard !bounds.isNull else { return }
        let insets = (top: topInset, right: 16.0, bottom: 24.0, left: 16.0)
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
                     isSmart: node.isSmart, size: GoalTree.HierarchyLayout.iconSize)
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
