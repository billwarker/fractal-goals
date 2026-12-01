import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import Charts
import SwiftUI

/// SessionSidePane at phone width, in the bottom sheet the dock opens: Details (the session's times,
/// complete and options, its goals or notes) or Progress (one activity against its past sessions).
struct SessionSidePane: View {
    let model: SessionDetailModel
    let pane: SessionDetailModel.Pane
    let run: (@escaping () async throws -> Void) -> Void
    @Binding var path: [Route]
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(pane.rawValue).font(Metric.font("lg", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: close) {
                    CloseGlyph().stroke(Palette.textPrimary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .frame(width: 14, height: 14).frame(width: 32, height: 32)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.leading, Metric.spacing("lg")).padding(.trailing, 6).padding(.vertical, 6)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
            switch pane {
            case .details:
                ScrollView {
                    SessionDetailsPane(model: model, run: run, path: $path)
                        .padding(Metric.spacing("lg"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            case .progress:
                SessionProgressPane(model: model, run: run, path: $path)
            }
        }
    }
}

/// The Details view: SessionInfoPanel, the completion and Options buttons, then Goal Hierarchy | Session Notes.
struct SessionDetailsPane: View {
    let model: SessionDetailModel
    let run: (@escaping () async throws -> Void) -> Void
    @Binding var path: [Route]
    @State private var expanded = false
    @State private var showNotes = false
    @State private var options = false
    @State private var confirmingDelete = false
    @State private var naming = false
    @State private var templateName = ""
    @State private var adjustingScope = false
    @State private var addingSubGoalFor: String?
    @State private var subGoalName = ""
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            info
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                HStack(spacing: Metric.spacing("sm")) {
                    completion
                    Button { options = true } label: {
                        Text("Options").font(Metric.font("md", weight: .medium)).foregroundStyle(Palette.brand)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(ColorMix("color-brand-primary", 18, "color-bg-card"), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(ColorMix("color-brand-primary", 55, "color-border"), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                if let pausedAt = model.pausedAt, !model.completed {
                    Text("Paused — completing now ends the session at \(time(pausedAt)).")
                        .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                }
            }
            Rectangle().fill(Palette.border).frame(height: 1)
            ToggleTabs(items: [("hierarchy", "Goal Hierarchy"), ("notes", "Session Notes")],
                       value: Binding(get: { showNotes ? "notes" : "hierarchy" }, set: { showNotes = $0 == "notes" }))
            if showNotes {
                SessionNotesList(model: model, run: run)
            } else {
                hierarchy
            }
        }
        .confirmationDialog("Session Options", isPresented: $options, titleVisibility: .visible) {
            if !model.completed {
                if model.paused {
                    Button("Resume Session") { run { try await model.resume() } }
                } else {
                    Button("Pause Session") { run { try await model.pause() } }
                }
            }
            Button("Save as Template") { templateName = model.name; naming = true }
            if model.completed {
                Button("Duplicate Session") {
                    run {
                        if let id = try await model.duplicateSession() {
                            path.append(.session(rootId: model.rootId, sessionId: id))
                        }
                    }
                }
            }
            Button("Delete Session", role: .destructive) { confirmingDelete = true }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Save as Template", isPresented: $naming) {
            TextField("Template name", text: $templateName)
            Button("Create Template") {
                let name = templateName
                run { try await model.saveAsTemplate(name) }
            }
            .disabled(templateName.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete this session?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) {
                run {
                    try await model.deleteSession()
                    if !path.isEmpty { path.removeLast() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its activities and notes are deleted with it.")
        }
    }

    static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = model.timeZone
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
    }

    private func date(_ text: String?) -> String {
        guard let date = text.flatMap(SessionCardContent.parseDate) else { return "—" }
        let formatter = DateFormatter()
        formatter.timeZone = model.timeZone
        formatter.dateFormat = "MMM d, yyyy h:mm a"
        return formatter.string(from: date)
    }

    /// SessionInfoPanel: the template badge, the activity and session clocks, and more when expanded.
    private var info: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            HStack {
                if let template = model.templateName {
                    TemplateNameBadge(name: template, color: model.templateColor, size: .xl)
                } else {
                    Text(model.name).font(Metric.font(size: 20, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                }
                Spacer()
                Button { expanded.toggle() } label: {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.textSecondary).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(expanded ? "Hide session details" : "Show session details")
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        clock("Activity", SessionTime.clock(model.activitySeconds(at: context.date), empty: "—"))
                        Spacer()
                        clock("Session", SessionTime.clock(model.sessionSeconds(at: context.date)))
                    }
                    if let pausedAt = model.pausedAt {
                        HStack(spacing: 6) {
                            Text("Status:").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                            Text("PAUSED \(SessionTime.clock(context.date.timeIntervalSince(pausedAt)))")
                                .font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(Palette.warning)
                        }
                    }
                }
            }
            if expanded {
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    SessionTimeField(label: "Start", value: model.session?["session_start"]?.string,
                                     counterpart: model.session?["session_end"]?.string, timeZone: model.timeZone, enabled: true,
                                     adjustable: true) { date in
                        run { try await model.updateSession(["session_start": date.map { .string(Self.iso($0)) } ?? .null]) }
                    }
                    SessionTimeField(label: "Stop", value: model.session?["session_end"]?.string,
                                     counterpart: model.session?["session_start"]?.string, timeZone: model.timeZone,
                                     enabled: model.session?["session_start"]?.string != nil, adjustable: true) { date in
                        run { try await model.updateSession(["session_end": date.map { .string(Self.iso($0)) } ?? .null]) }
                    }
                    if (model.session?["total_paused_seconds"]?.number ?? 0) > 0 || model.paused {
                        row("Paused Time:", SessionTime.clock(model.session?["total_paused_seconds"]?.number))
                    }
                    row("Created:", date(model.session?["created_at"]?.string))
                    row("Planned:", "\(model.session?["attributes"]?["session_data"]?["total_duration_minutes"]?.number.map { String(Int($0)) } ?? "—") min")
                }
            }
        }
    }

    private func clock(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            Text(value).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(Palette.success)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            Text(value).font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
        }
    }

    /// SessionCompletionButton: "Complete" filled green, or "Completed" with its check once done.
    private var completion: some View {
        Button { run { try await model.setCompleted(!model.completed) } } label: {
            HStack(spacing: Metric.spacing("sm")) {
                if model.completed {
                    Circle().fill(ColorMix("color-brand-success", 16, "transparent"))
                        .overlay(Circle().strokeBorder(ColorMix("color-brand-success", 55, "transparent"), lineWidth: 1))
                        .overlay(Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.success))
                        .frame(width: 22, height: 22)
                }
                Text(model.completed ? "Completed" : "✓ Complete").font(Metric.font("md", weight: .medium))
                    .foregroundStyle(model.completed ? AnyShapeStyle(Palette.success) : AnyShapeStyle(Color.white))
            }
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(model.completed ? AnyShapeStyle(.clear) : AnyShapeStyle(Palette.success), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.success, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.completed ? "Mark session incomplete" : "Complete session")
    }

    // MARK: Goal hierarchy

    @ViewBuilder private var hierarchy: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            HStack {
                Text("SESSION GOALS").font(Metric.font("xs", weight: .bold)).tracking(0.6).foregroundStyle(Palette.textSecondary)
                Spacer()
                if !model.completed {
                    Button("Adjust scope") { adjustingScope = true }
                        .font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.brand)
                        .buttonStyle(.plain)
                }
            }
            if model.goalsViewStale { Text("Showing what this phone kept. Connect to refresh.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted) }
            if let view = model.goalsView, let tree = view["goal_tree"].present {
                let shown = Set(["automatic_goal_ids", "manual_goal_ids", "session_goal_ids"].flatMap { view[$0]?.array?.compactMap(\.string) ?? [] })
                let rows = Self.rows(tree, shown: shown)
                GoalHierarchyRows(rows: rows, levels: model.levels, edgeState: Self.edgeStates(rows, view: view, model: model),
                                  open: { id in path.append(.goal(rootId: model.rootId, goalId: id)) },
                                  addSubGoal: model.completed ? nil : { id in subGoalName = ""; addingSubGoalFor = id })
            } else {
                Text("Goals need a connection the first time.")
                    .font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            }
        }
        .fgModal(isPresented: $adjustingScope) {
            let currentIds = model.goalsView?["manual_goal_ids"]?.array?.compactMap(\.string)
                ?? model.session?["attributes"]?["goal_ids"]?.array?.compactMap(\.string) ?? []
            let tree = model.goalsView?["goal_tree"]
            let allRows = tree.map { Self.allTreeOptions($0) } ?? []
            GoalPicker(options: allRows, levels: model.levels, initial: currentIds, apply: { chosen in
                run {
                    _ = try await OnlineAction.send(app, "PUT", "\(model.rootId)/sessions/\(model.sessionId)",
                                                    body: ["goal_ids": .array(chosen.map(JSONValue.string))])
                    await app.syncNow()
                }
            }, close: { adjustingScope = false })
        }
        .alert("Add Sub-goal", isPresented: Binding(get: { addingSubGoalFor != nil }, set: { if !$0 { addingSubGoalFor = nil } })) {
            TextField("Sub-goal name", text: $subGoalName)
            Button("Create") {
                guard let parentId = addingSubGoalFor else { return }
                let trimmed = subGoalName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                addingSubGoalFor = nil
                run {
                    _ = try await OnlineAction.send(app, "POST", "\(model.rootId)/goals",
                                                    body: ["name": .string(trimmed), "parent_id": .string(parentId)])
                    await app.syncNow()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    static func allTreeOptions(_ node: JSONValue, depth: Int = 0) -> [(goal: JSONValue, depth: Int)] {
        var result: [(goal: JSONValue, depth: Int)] = [(node, depth)]
        for child in node["children"]?.array ?? [] {
            result.append(contentsOf: allTreeOptions(child, depth: depth + 1))
        }
        return result
    }

    /// useGoalHierarchyHighlights' getGoalConnectorEdgeState, by child goal: "selected" along the chosen
    /// activity's goals and their ancestors, "completed" where a completed activity counts, "solid"
    /// where any of the session's activities counts, else "dashed".
    static func edgeStates(_ rows: [GoalHierarchyRows.Row], view: JSONValue, model: SessionDetailModel) -> [String: GoalHierarchyRows.Edge] {
        let parent = Dictionary(rows.compactMap { row in row.goal["id"]?.string.map { ($0, row.parentId) } }, uniquingKeysWith: { a, _ in a })
        let withAncestors = { (ids: Set<String>) -> Set<String> in
            var all = ids
            for id in ids {
                var cursor = parent[id] ?? nil
                while let next = cursor, all.insert(next).inserted { cursor = parent[next] ?? nil }
            }
            return all
        }
        let goalsFor = { (definitionIds: [String]) in
            Set(definitionIds.flatMap { view["activity_goal_ids_by_activity"]?[$0]?.array?.compactMap(\.string) ?? [] })
        }
        let instances = model.instances
        let evidence = withAncestors(goalsFor(instances.compactMap { $0["activity_definition_id"]?.string })
            .union(instances.flatMap { $0["associated_goal_ids"]?.array?.compactMap(\.string) ?? [] }))
        let completed = withAncestors(goalsFor(instances.filter { $0["completed"]?.bool == true }.compactMap { $0["activity_definition_id"]?.string }))
        let chosen = model.selectedInstanceId.flatMap(model.instance)?["activity_definition_id"]?.string
        let selected = chosen.map { withAncestors(goalsFor([$0])) } ?? []
        var states: [String: GoalHierarchyRows.Edge] = [:]
        for row in rows {
            guard let id = row.goal["id"]?.string else { continue }
            states[id] = selected.contains(id) ? .selected : completed.contains(id) ? .completed : evidence.contains(id) ? .solid : .dashed
        }
        return states
    }

    /// The tree's goals this session reaches (and the goals above them), in order, with each row's
    /// parent for its connector.
    static func rows(_ tree: JSONValue, shown: Set<String>) -> [GoalHierarchyRows.Row] {
        func keep(_ node: JSONValue) -> Bool {
            shown.contains(node["id"]?.string ?? "") || (node["children"]?.array ?? []).contains(where: keep)
        }
        var rows: [GoalHierarchyRows.Row] = []
        func visit(_ node: JSONValue, depth: Int, parent: String?) {
            rows.append(.init(goal: node, depth: depth, parentId: parent))
            for child in (node["children"]?.array ?? []).filter(keep) { visit(child, depth: depth + 1, parent: node["id"]?.string) }
        }
        if keep(tree) { visit(tree, depth: 0, parent: nil) }
        return rows
    }
}

/// GoalHierarchyList's session variant: a 16pt icon per goal, indented 24pt a level, each joined to
/// its parent by a line from the parent icon's centre straight down and across to the child's, cut
/// back 2pt around every icon (renderConnectorEdges).
struct GoalHierarchyRows: View {
    struct Row: Hashable {
        let goal: JSONValue
        let depth: Int
        let parentId: String?
    }

    enum Edge { case selected, completed, solid, dashed }

    let rows: [Row]
    let levels: GoalLevels
    let edgeState: [String: Edge]
    let open: (String) -> Void
    var addSubGoal: ((String) -> Void)? = nil
    @Environment(\.colorScheme) private var scheme

    struct IconAnchors: PreferenceKey {
        static let defaultValue: [String: Anchor<CGRect>] = [:]
        static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
            value.merge(nextValue()) { $1 }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows, id: \.self) { row in
                let id = row.goal["id"]?.string ?? ""
                let dark = scheme == .dark
                let done = row.goal["completed"]?.bool == true
                HStack(alignment: .top, spacing: Metric.spacing("md")) {
                    GoalIcon(shape: levels.icon(for: row.goal),
                             color: Color(hex: done ? levels.completedColor(dark: dark) : levels.color(for: row.goal, dark: dark)),
                             secondaryColor: Color(hex: done ? levels.completedSecondaryColor(dark: dark) : levels.secondaryColor(for: row.goal, dark: dark)),
                             isSmart: row.goal["is_smart"]?.bool ?? false, size: 16)
                        .frame(width: 16, height: 16)
                        .anchorPreference(key: IconAnchors.self, value: .bounds) { [id: $0] }
                        .padding(.top, 1)
                    Text(row.goal["name"]?.string ?? "").font(Metric.font("base", weight: edgeState[id] == .selected ? .semibold : .regular))
                        .foregroundStyle(Palette.textPrimary).lineHeight(15, 18)
                        .fixedSize(horizontal: false, vertical: true)
                        // VoiceOver opens the goal by its name; the row's add button keeps its own action.
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction(.default) { open(id) }
                    Spacer(minLength: 4)
                    if let addSubGoal, !done, GoalTree.childTypeName(for: row.goal["type"]?.string) != nil {
                        Button { addSubGoal(id) } label: {
                            Image(systemName: "plus.circle").font(.system(size: 14)).foregroundStyle(Palette.textMuted)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Add sub-goal")
                    }
                }
                .padding(.leading, CGFloat(row.depth) * 24)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { open(id) }
            }
        }
        .backgroundPreferenceValue(IconAnchors.self) { anchors in
            GeometryReader { box in
                let dark = scheme == .dark
                let centre = { (id: String) -> (point: CGPoint, radius: CGFloat)? in
                    anchors[id].map { anchor in
                        let rect = box[anchor]
                        return (CGPoint(x: rect.midX, y: rect.midY), max(rect.width, rect.height) / 2)
                    }
                }
                let edges: [(from: CGPoint, to: CGPoint, state: Edge)] = rows.compactMap { row in
                    guard let id = row.goal["id"]?.string, let parent = row.parentId,
                          let from = centre(parent)?.point, let to = centre(id)?.point else { return nil }
                    return (from, to, edgeState[id] ?? .dashed)
                }
                let cutouts = rows.compactMap { $0.goal["id"]?.string.flatMap(centre) }
                Canvas { context, _ in
                    // Plain edges first, highlighted ones on top.
                    for state in [Edge.dashed, .solid, .completed, .selected] {
                        for edge in edges where edge.state == state {
                            var path = Path()
                            path.move(to: edge.from)
                            path.addLine(to: CGPoint(x: edge.from.x, y: edge.to.y))
                            path.addLine(to: edge.to)
                            let color: Color, width: CGFloat, dash: [CGFloat], opacity: Double
                            switch state {
                            case .selected: (color, width, dash, opacity) = (ThemeColor("color-brand-secondary").color(dark: dark), 2, [], 1)
                            case .completed: (color, width, dash, opacity) = (ThemeColor("color-active-branch-line").color(dark: dark), 2.25, [], 0.88)
                            case .solid: (color, width, dash, opacity) = (Palette.border.color(dark: dark), 1, [], 1)
                            case .dashed: (color, width, dash, opacity) = (Palette.border.color(dark: dark), 1, [5, 5], 1)
                            }
                            context.opacity = opacity
                            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .square, lineJoin: .miter, dash: dash))
                        }
                    }
                    // The 2pt gap round every icon.
                    context.opacity = 1
                    context.blendMode = .destinationOut
                    for cutout in cutouts {
                        let r = cutout.radius + 2
                        context.fill(Path(ellipseIn: CGRect(x: cutout.point.x - r, y: cutout.point.y - r, width: r * 2, height: r * 2)), with: .color(.black))
                    }
                }
                .allowsHitTesting(false)
            }
        }
    }
}

/// SessionNotesPanel: a box to add a session note, notes carried in from earlier sessions, then the
/// session's own, newest first.
struct SessionNotesList: View {
    let model: SessionDetailModel
    let run: (@escaping () async throws -> Void) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SessionNoteComposer(model: model, placeholder: "Add a session note...") { content, attachments in
                run { try await model.addNote(content, attachments: attachments) }
            }
            let carried = SessionDetailModel.carried(model.carriedNotes, sessionId: model.sessionId)
            ForEach(carried, id: \.self) { note in SessionNoteRow(model: model, note: note, carried: true, run: run) }
            if model.sessionNotes.isEmpty && carried.isEmpty {
                Text("No session notes yet.").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            }
            ForEach(model.sessionNotes, id: \.self) { note in SessionNoteRow(model: model, note: note, run: run) }
        }
    }
}

/// The Progress view: pinned Select Activity picker at top, then chart, compare controls, and past sessions.
struct SessionProgressPane: View {
    let model: SessionDetailModel
    let run: (@escaping () async throws -> Void) -> Void
    @Binding var path: [Route]
    @State private var timeline: CachedRead?
    @State private var showCompare = true
    @State private var pickingSpecificTags = false
    @State private var historyLimit = 20

    private var instance: JSONValue? {
        model.selectedInstanceId.flatMap(model.instance) ?? model.orderedInstances.first
    }

    private var activityOptions: [(id: String, name: String)] {
        var seen = Set<String>()
        var options: [(id: String, name: String)] = []
        for candidate in model.orderedInstances {
            guard let instanceId = candidate["id"]?.string else { continue }
            let key = candidate["activity_definition_id"]?.string ?? instanceId
            guard seen.insert(key).inserted else { continue }
            let name = model.definition(for: candidate)?["name"]?.string ?? candidate["name"]?.string ?? "Activity"
            options.append((instanceId, name))
        }
        return options
    }

    private var selectedActivityName: String {
        guard let instance else { return "No activities in session" }
        return model.definition(for: instance)?["name"]?.string ?? instance["name"]?.string ?? "Activity"
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                Text("Select Activity").font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                Menu {
                    ForEach(activityOptions, id: \.id) { option in
                        Button(option.name) {
                            model.selectedInstanceId = option.id
                            model.selectedSetIndex = nil
                        }
                    }
                } label: {
                    HStack {
                        Text(selectedActivityName).font(Metric.font("base")).foregroundStyle(Palette.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    }
                    .padding(.horizontal, Metric.spacing("md")).frame(minHeight: 40)
                    .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                }
            }
            .padding(.horizontal, Metric.spacing("lg")).padding(.vertical, Metric.spacing("md"))
            .background(ThemeColor("color-bg-surface"))
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
                    if let instance {
                        ProgressChartCard(model: model, instance: instance)
                        compare(instance)
                        pastSessions
                    } else {
                        Text("Select an activity to view previous sessions")
                            .font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
                    }
                }
                .padding(Metric.spacing("lg"))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task(id: instance?["id"]?.string.map { "\($0):\(historyLimit):\(instance?["comparison_context"].map { "\($0)" } ?? "")" }) {
            guard let instance, let read = model.makeProgressTimeline(instance, limit: historyLimit) else { return }
            timeline = read
            await read.load()
        }
    }

    /// ProgressCompareControls: Any session / Same template / Same program day, and Same tags,
    /// Specific tags or All history.
    private func compare(_ instance: JSONValue) -> some View {
        let context = instance["comparison_context"] ?? [:]
        let mode = context["mode"]?.string ?? "same_tags"
        let sameTemplate = context["same_template"]?.bool == true
        let sameDay = context["same_program_day"]?.bool == true
        let scope = [sameDay ? "Same day" : nil, sameTemplate ? "Same template" : nil].compactMap { $0 }.joined(separator: " | ")
        let total = timeline?.value?["total"]?.number.map { Int($0) }
        let all = timeline?.value?["total_all"]?.number.map { Int($0) }
        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            Text("Compare with").font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
            VStack(alignment: .leading, spacing: 10) {
                Button { showCompare.toggle() } label: {
                    HStack {
                        Text(scope.isEmpty ? "Any session" : scope).font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.textPrimary)
                        Spacer()
                        if let total, let all { Text("\(total) of \(all)").font(Metric.font("xs")).foregroundStyle(Palette.textMuted) }
                        Image(systemName: showCompare ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .frame(minHeight: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if showCompare {
                    Text("Within").font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    checkRow("Same template", on: sameTemplate, badge: context["template"]?["name"]?.string,
                             badgeColor: context["template"]?["template_color"]?.string ?? context["template"]?["color"]?.string ?? model.templateColor) {
                        run { try await model.setComparison(instance, mode: mode, sameTemplate: !sameTemplate, sameProgramDay: sameDay) }
                    }
                    checkRow("Same program day", on: sameDay, badge: context["program_day"]?["name"]?.string,
                             enabled: context["program_day"].present != nil) {
                        run { try await model.setComparison(instance, mode: mode, sameTemplate: sameTemplate, sameProgramDay: !sameDay) }
                    }
                    ToggleTabs(items: [("same_tags", "Same tags"), ("tags", "Specific tags"), ("all", "All history")],
                               value: Binding(get: { mode }, set: { next in
                                   run { try await model.setComparison(instance, mode: next, sameTemplate: sameTemplate, sameProgramDay: sameDay) }
                               }))
                    if mode == "tags" {
                        let chosenTags = (context["tag_ids"]?.array ?? []).compactMap(\.string)
                        Button { pickingSpecificTags = true } label: {
                            HStack {
                                Image(systemName: "tag").font(.system(size: 12))
                                Text(chosenTags.isEmpty ? "Choose specific tags…" : "\(chosenTags.count) tag\(chosenTags.count == 1 ? "" : "s") selected")
                                    .font(Metric.font("xs", weight: .semibold))
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 10))
                            }
                            .foregroundStyle(Palette.brand)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border))
                        }
                        .buttonStyle(.plain)
                        .fgModal(isPresented: $pickingSpecificTags) {
                            SpecificTagsPickerSheet(model: model, initial: Set(chosenTags)) { selectedIds in
                                pickingSpecificTags = false
                                run {
                                    try await model.setComparison(instance, mode: "tags", tagIds: selectedIds,
                                                                  sameTemplate: sameTemplate, sameProgramDay: sameDay)
                                }
                            }
                        }
                    }
                    Text(mode == "all" ? "Every past session of this activity"
                         : mode == "tags" ? "Past sessions with the chosen tags" : (instance["tags"]?.array ?? []).isEmpty
                            ? "Past sessions with no tags on this activity" : "Past sessions with the same tags")
                        .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                }
            }
            .padding(Metric.spacing("md"))
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
        }
    }

    private func checkRow(_ title: String, on: Bool, badge: String?, badgeColor: String? = nil, enabled: Bool = true, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack(spacing: Metric.spacing("sm")) {
                PickerCheck(checked: on).scaleEffect(0.75).frame(width: 15, height: 15)
                Text(title).font(Metric.font("sm")).foregroundStyle(enabled ? Palette.textPrimary : Palette.textMuted)
                if let badge {
                    if let badgeColor {
                        FeedTemplateBadge(name: badge, color: badgeColor)
                            .padding(.leading, Metric.spacing("sm"))
                    } else {
                        Text(badge).font(Metric.font("2xs", weight: .medium)).foregroundStyle(Palette.brand).fixedSize()
                            .padding(.horizontal, 6).padding(.vertical, Metric.spacing("2xs"))
                            .background(ColorMix("color-brand-primary", 10, "color-bg-card"), in: RoundedRectangle(cornerRadius: 3))
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(ColorMix("color-brand-primary", 45, "color-border"), lineWidth: 1))
                            .padding(.leading, Metric.spacing("sm"))
                    }
                }
            }
            .frame(minHeight: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The past sessions list: the last one, then earlier ones.
    @ViewBuilder private var pastSessions: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            Text("Past sessions").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
            if let notice = timeline?.staleNotice { Text(notice).font(Metric.font("xs")).foregroundStyle(Palette.textMuted) }
            let items = timeline?.value?["items"]?.array ?? []
            if timeline?.value == nil {
                Text(timeline?.failure == nil ? "Loading…" : "Past sessions need a connection the first time.")
                    .font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            } else if items.isEmpty {
                Text("No past sessions to compare with yet.").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            }
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index == 0 { heading("LAST SESSION") }
                if index == 1 { heading("EARLIER SESSIONS") }
                pastCard(item)
            }
            if timeline?.value?["has_more"]?.bool == true {
                Button {
                    historyLimit += 20
                } label: {
                    Text("Load older history")
                        .font(Metric.font("xs", weight: .medium))
                        .foregroundStyle(Palette.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(Metric.font("2xs", weight: .semibold)).tracking(0.5).foregroundStyle(Palette.textMuted)
    }

    private func formatPastDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded(.down))
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }

    private func formatNoteTime(_ text: String?) -> String {
        guard let date = text.flatMap(SessionCardContent.parseDate) else { return "" }
        let formatter = DateFormatter()
        formatter.timeZone = model.timeZone
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
    }

    private func metricHintView(_ hint: String?, improved: Bool?) -> some View {
        Group {
            if let hint {
                Text(hint)
                    .font(Metric.font("xs", weight: .medium))
                    .foregroundStyle(improved == true ? Palette.success : improved == false ? Palette.danger : Palette.textMuted)
                    .fixedSize()
            }
        }
    }

    private func pastCard(_ item: JSONValue) -> some View {
        let date = (item["session_date"]?.string ?? item["created_at"]?.string).flatMap(SessionCardContent.parseDate)
        let formatter = DateFormatter()
        formatter.timeZone = model.timeZone
        formatter.dateFormat = "MMM d, yyyy"
        let template = item["session_template_name"]?.string ?? item["session_name"]?.string
        let templateColor = SessionCardContent.templateColor(item)
        let definition = model.definition(for: item) ?? instance.flatMap(model.definition(for:))
        let content = ActivityCardContent(activity: item.object.map { var row = $0; row["type"] = "activity"; return .object(row) } ?? item,
                                          definition: definition, groups: model.groups, stats: nil, rootDeltaMode: nil)
        let itemNotes = item["notes"]?.array ?? []
        return Button {
            if let session = item["session_id"]?.string { path.append(.session(rootId: model.rootId, sessionId: session, instanceId: item["id"]?.string)) }
        } label: {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                HStack {
                    Text(date.map(formatter.string(from:)) ?? "").font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.success)
                    Spacer()
                    if let seconds = item["duration_seconds"]?.number, seconds > 0 {
                        Label(formatPastDuration(seconds), systemImage: "clock")
                            .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    }
                }
                if let template {
                    FeedTemplateBadge(name: template, color: templateColor)
                }
                if !content.tags.isEmpty {
                    TagBadges(tags: content.tags)
                }
                if !content.sets.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(content.sets, id: \.index) { set in
                            HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                                Text("#\(set.index + 1)").font(Metric.font("2xs", weight: .bold)).foregroundStyle(Palette.textMuted)
                                    .padding(.top, 3)
                                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                                    if !set.splits.isEmpty {
                                        ForEach(set.splits, id: \.name) { split in
                                            FlowLayout(spacing: 6, lineSpacing: 4) {
                                                if !split.name.isEmpty {
                                                    Text(split.name).font(Metric.font("2xs", weight: .semibold)).foregroundStyle(Palette.textMuted)
                                                }
                                                ForEach(split.metrics, id: \.metricId) { metric in
                                                    HStack(spacing: 5) {
                                                        Text("\(metric.name): \(metric.value)")
                                                            .font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                                                            .padding(.horizontal, 6).padding(.vertical, Metric.spacing("2xs"))
                                                            .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                                        metricHintView(metric.hint, improved: metric.improved)
                                                    }
                                                }
                                            }
                                        }
                                    } else {
                                        FlowLayout(spacing: 6, lineSpacing: 4) {
                                            ForEach(set.metrics, id: \.metricId) { metric in
                                                HStack(spacing: 5) {
                                                    Text("\(metric.name): \(metric.value)")
                                                        .font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                                                        .padding(.horizontal, 6).padding(.vertical, Metric.spacing("2xs"))
                                                        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                                    metricHintView(metric.hint, improved: metric.improved)
                                                }
                                            }
                                        }
                                    }
                                    if !set.tags.isEmpty {
                                        TagBadges(tags: set.tags)
                                    }
                                    if let yield = set.yield {
                                        Text("Yield: \(yield)").font(Metric.font("2xs", weight: .medium)).foregroundStyle(Palette.textMuted)
                                    }
                                }
                            }
                        }
                        if !content.summary.isEmpty {
                            FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: 4) {
                                ForEach(content.summary, id: \.label) { row in
                                    HStack(spacing: Metric.spacing("xs")) {
                                        Text(row.label).font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
                                        Text(row.value).font(Metric.font("2xs", weight: .semibold)).foregroundStyle(Palette.textSecondary)
                                        if let delta = row.delta {
                                            Text(delta).font(Metric.font("2xs", weight: .medium))
                                                .foregroundStyle(row.improved ? Palette.success : Palette.danger)
                                        }
                                    }
                                }
                            }
                            .padding(.top, Metric.spacing("2xs"))
                        }
                    }
                } else if !content.singleMetrics.isEmpty {
                    FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: 6) {
                        ForEach(content.singleMetrics, id: \.metricId) { metric in
                            HStack(spacing: 6) {
                                Text("\(metric.name): \(metric.value)")
                                    .font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                                    .padding(.horizontal, Metric.spacing("sm")).padding(.vertical, Metric.spacing("xs"))
                                    .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                metricHintView(metric.hint, improved: metric.improved)
                            }
                        }
                    }
                }
                if !itemNotes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Rectangle().fill(Palette.border).frame(height: 1)
                        ForEach(Array(itemNotes.enumerated()), id: \.offset) { _, note in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    let timeText = formatNoteTime(note["created_at"]?.string)
                                    if !timeText.isEmpty {
                                        Text(timeText)
                                            .font(Metric.font("2xs")).italic()
                                            .foregroundStyle(Palette.textMuted)
                                    }
                                    if let setIdx = note["set_index"]?.number {
                                        Text("Set \(Int(setIdx) + 1)")
                                            .font(Metric.font(size: 10, weight: .medium))
                                            .foregroundStyle(Palette.textSecondary)
                                            .padding(.horizontal, Metric.spacing("xs")).padding(.vertical, 1)
                                            .background(Palette.input, in: RoundedRectangle(cornerRadius: 3))
                                    }
                                }
                                if let text = note["content"]?.string, !text.isEmpty {
                                    Text(text)
                                        .font(Metric.font("xs"))
                                        .foregroundStyle(Palette.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .multilineTextAlignment(.leading)
                                }
                            }
                        }
                    }
                    .padding(.top, Metric.spacing("2xs"))
                }
            }
            .padding(Metric.spacing("md"))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// ProgressChartView: the chosen activity's past sessions as the web's chart draws them, with chart
/// settings (instance.progress-chart), goal threshold lines, and an expanded modal view.
struct ProgressChartCard: View {
    let model: SessionDetailModel
    let instance: JSONValue
    var height: CGFloat = 200
    var expandable = true
    @State private var read: CachedRead?
    @State private var showSettings = false
    @State private var showGoalLines = true
    @State private var forcedKind: String = "auto"
    @State private var expanded = false

    private var goalThresholds: [(label: String, value: Double)] {
        guard showGoalLines, let actId = instance["activity_definition_id"]?.string,
              let tree = model.goalsView?["goal_tree"] else { return [] }
        var lines: [(String, Double)] = []
        func visit(_ node: JSONValue) {
            if let cond = node["condition"] ?? node["attributes"]?["condition"],
               cond["activity_definition_id"]?.string == actId {
                if let val = cond["target_value"]?.number {
                    lines.append((node["name"]?.string ?? "Goal", val))
                } else if let ruleVal = cond["rules"]?.array?.first?["value"]?.number {
                    lines.append((node["name"]?.string ?? "Goal", ruleVal))
                }
            }
            for child in node["children"]?.array ?? [] { visit(child) }
        }
        visit(tree)
        return lines
    }

    @Environment(\.colorScheme) private var scheme

    private func trendTickIndices(count: Int) -> [Int] {
        guard count > 0 else { return [] }
        if count <= 4 { return Array(0..<count) }
        let slots = 4
        var indices: [Int] = []
        for i in 0..<slots {
            let idx = Int((Double(i) * Double(count - 1) / Double(slots - 1)).rounded())
            if indices.last != idx { indices.append(idx) }
        }
        return indices
    }

    private func shortDate(_ date: Date?) -> String {
        guard let date else { return "" }
        let formatter = DateFormatter()
        formatter.timeZone = model.timeZone
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }

    private func yDomain(points: [ProgressSeries.Point]) -> ClosedRange<Double> {
        let allValues = points.map(\.y) + goalThresholds.map(\.value)
        let rawMin = allValues.min() ?? 0
        let rawMax = allValues.max() ?? 10
        let lower = rawMin >= 0 ? 0.0 : rawMin
        let upper: Double
        if rawMax <= lower {
            upper = lower + 10
        } else if rawMax <= 10 && lower == 0 {
            upper = 10
        } else {
            let pad = max(1, (rawMax - lower) * 0.1)
            upper = (rawMax + pad).rounded(.up)
        }
        return lower...upper
    }

    var body: some View {
        let series = read?.value.map(ProgressSeries.init)
        let drawTrend = forcedKind == "trend" || (forcedKind == "auto" && series?.kind == .trend)
        let dark = scheme == .dark
        let lineColor = Palette.brand.color(dark: dark)
        let cardFill = Palette.card.color(dark: dark)
        let gridColor = Palette.border.color(dark: dark).opacity(0.6)
        let axisTextColor = Palette.textMuted.color(dark: dark)
        let heading = (series?.title.isEmpty == false ? series?.title : nil) ?? "Progress Chart"

        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack(spacing: Metric.spacing("sm")) {
                Text(heading).font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                Spacer()
                if !expandable {
                    Button { showSettings.toggle() } label: {
                        Image(systemName: "slider.horizontal.3").font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chart settings")
                }
                if expandable {
                    Button { expanded = true } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Expand chart")
                }
            }
            if showSettings && !expandable {
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    ToggleTabs(items: [("auto", "Auto"), ("trend", "Trend"), ("scatter", "Scatter")], value: $forcedKind, compact: true)
                    Toggle("Show goal threshold lines", isOn: $showGoalLines)
                        .toggleStyle(CheckboxStyle())
                        .font(Metric.font("xs"))
                }
                .padding(Metric.spacing("sm"))
                .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            }
            if let series, series.kind != .none, !series.points.isEmpty {
                let indexed = Array(series.points.enumerated())
                let ticks = trendTickIndices(count: series.points.count)
                let domain = yDomain(points: series.points)
                Chart {
                    ForEach(indexed, id: \.element.id) { index, point in
                        if drawTrend {
                            LineMark(x: .value("Session", index), y: .value(series.yLabel, point.y))
                                .foregroundStyle(lineColor)
                                .lineStyle(StrokeStyle(lineWidth: 1.5))
                            PointMark(x: .value("Session", index), y: .value(series.yLabel, point.y))
                                .symbol {
                                    if point.current {
                                        Rectangle()
                                            .fill(Color(hex: "#c99738"))
                                            .frame(width: 9, height: 9)
                                            .rotationEffect(.degrees(45))
                                    } else {
                                        Circle()
                                            .fill(cardFill)
                                            .overlay(Circle().stroke(lineColor, lineWidth: 1.5))
                                            .frame(width: 5.5, height: 5.5)
                                    }
                                }
                        } else {
                            PointMark(x: .value(series.xLabel, point.x), y: .value(series.yLabel, point.y))
                                .symbol {
                                    if point.current {
                                        Rectangle()
                                            .fill(Color(hex: "#c99738"))
                                            .frame(width: 9, height: 9)
                                            .rotationEffect(.degrees(45))
                                    } else {
                                        Circle()
                                            .fill(cardFill)
                                            .overlay(Circle().stroke(lineColor, lineWidth: 1.5))
                                            .frame(width: 6, height: 6)
                                    }
                                }
                        }
                    }
                    ForEach(Array(goalThresholds.enumerated()), id: \.offset) { _, line in
                        RuleMark(y: .value(line.label, line.value))
                            .foregroundStyle(Palette.success.color(dark: dark))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            .annotation(position: .top, alignment: .leading) {
                                Text(line.label).font(Metric.font(size: 10, weight: .semibold)).foregroundStyle(Palette.success)
                            }
                    }
                }
                .chartYScale(domain: domain)
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75)).foregroundStyle(gridColor)
                        AxisValueLabel {
                            if let num = value.as(Double.self) {
                                Text(ProgressAggregations.format(num))
                                    .font(Metric.font(size: 10))
                                    .foregroundStyle(axisTextColor)
                            }
                        }
                    }
                }
                .modifier(TrendXAxis(drawTrend: drawTrend, points: series.points, ticks: ticks,
                                     gridColor: gridColor, textColor: axisTextColor, formatDate: shortDate))
                .chartXAxisLabel(!drawTrend && !expandable ? series.xLabel : "")
                .chartYAxisLabel(!expandable ? series.yLabel : "")
                .frame(height: expandable ? 160 : height)
                .accessibilityLabel("\(heading), \(series.points.count) sessions")

                HStack(spacing: 6) {
                    Circle().fill(lineColor).frame(width: 7, height: 7)
                    Text(series.seriesName.isEmpty ? series.yLabel : series.seriesName)
                        .font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
                    Text("·").font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
                    Text("\(series.points.count) session\(series.points.count == 1 ? "" : "s")")
                        .font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
                }
                .padding(.top, Metric.spacing("2xs"))
            } else if read?.value == nil {
                Text(read?.failure == nil ? "Loading chart…" : "The chart needs a connection the first time.")
                    .font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            } else {
                Text("Nothing to chart yet.").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            }
        }
        .padding(Metric.spacing("md"))
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
        .task(id: "\(instance["id"]?.string ?? ""):\(instance["comparison_context"].map { "\($0)" } ?? "")") {
            guard let next = model.makeProgressSeries(instance) else { return }
            read = next
            await next.load()
        }
        .fgModal(isPresented: $expanded) {
            WebModal(title: heading) {
                ProgressChartCard(model: model, instance: instance, height: 320, expandable: false)
            }
        }
    }
}

private struct SpecificTagsPickerSheet: View {
    let model: SessionDetailModel
    let initial: Set<String>
    let apply: ([String]) -> Void
    @State private var selected: Set<String> = []
    @State private var catalog: CachedRead?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let tags = (catalog?.value?.array ?? catalog?.value?["tags"]?.array ?? [])
            .filter { $0["archived_at"].present == nil }
        WebModal(title: "Specific Tags", primary: "Apply", primaryAction: { apply(Array(selected)) }) {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                if tags.isEmpty {
                    Text("No tags yet.").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
                }
                ForEach(tags, id: \.self) { tag in
                    let tid = tag["id"]?.string ?? ""
                    let on = selected.contains(tid)
                    Button {
                        if on { selected.remove(tid) } else { selected.insert(tid) }
                    } label: {
                        HStack(spacing: Metric.spacing("sm")) {
                            PickerCheck(checked: on)
                            Text(tag["name"]?.string ?? "").font(Metric.font("md")).foregroundStyle(Palette.textPrimary)
                            Spacer()
                        }
                        .padding(.vertical, Metric.spacing("xs"))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .onAppear { selected = initial }
        .task {
            let read = model.makeTagCatalog()
            catalog = read
            await read.load()
        }
    }
}

private struct TrendXAxis: ViewModifier {
    let drawTrend: Bool
    let points: [ProgressSeries.Point]
    let ticks: [Int]
    let gridColor: Color
    let textColor: Color
    let formatDate: (Date?) -> String

    func body(content: Content) -> some View {
        if drawTrend {
            content
                .chartXScale(domain: 0...max(1, points.count - 1))
                .chartXAxis {
                    AxisMarks(values: ticks) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75)).foregroundStyle(gridColor)
                        AxisValueLabel {
                            if let index = value.as(Int.self), points.indices.contains(index) {
                                Text(formatDate(points[index].date))
                                    .font(Metric.font(size: 10))
                                    .foregroundStyle(textColor)
                            }
                        }
                    }
                }
        } else {
            content
                .chartXScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75)).foregroundStyle(gridColor)
                        AxisValueLabel {
                            if let num = value.as(Double.self) {
                                Text(ProgressAggregations.format(num))
                                    .font(Metric.font(size: 10))
                                    .foregroundStyle(textColor)
                            }
                        }
                    }
                }
        }
    }
}
