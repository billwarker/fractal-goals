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
                Text(pane.rawValue).font(Metric.font(size: 16, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: close) {
                    CloseGlyph().stroke(Palette.textPrimary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .frame(width: 14, height: 14).frame(width: 32, height: 32)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border, lineWidth: 1))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 6)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
            ScrollView {
                Group {
                    switch pane {
                    case .details: SessionDetailsPane(model: model, run: run, path: $path)
                    case .progress: SessionProgressPane(model: model, run: run, path: $path)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            info
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    completion
                    Button { options = true } label: {
                        Text("Options").font(Metric.font(size: 14, weight: .medium)).foregroundStyle(Palette.brand)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(ColorMix("color-brand-primary", 18, "color-bg-card"), in: RoundedRectangle(cornerRadius: 4))
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(ColorMix("color-brand-primary", 55, "color-border"), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                if let pausedAt = model.pausedAt, !model.completed {
                    Text("Paused — completing now ends the session at \(time(pausedAt)).")
                        .font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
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
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if let template = model.templateName {
                    let color = Color(hex: model.templateColor)
                    Text(template).font(Metric.font(size: 20, weight: .semibold)).foregroundStyle(color)
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(color.opacity(0.45), lineWidth: 1))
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
                            Text("Status:").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
                            Text("PAUSED \(SessionTime.clock(context.date.timeIntervalSince(pausedAt)))")
                                .font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(Palette.warning)
                        }
                    }
                }
            }
            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    row("Started:", date(model.session?["session_start"]?.string))
                    row("Ended:", date(model.session?["session_end"]?.string))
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
            Text(label).font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
            Text(value).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(Palette.success)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label).font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
            Text(value).font(Metric.font(size: 13)).foregroundStyle(Palette.textPrimary)
        }
    }

    /// SessionCompletionButton: "Complete" filled green, or "Completed" with its check once done.
    private var completion: some View {
        Button { run { try await model.setCompleted(!model.completed) } } label: {
            HStack(spacing: 8) {
                if model.completed {
                    Circle().fill(ColorMix("color-brand-success", 16, "transparent"))
                        .overlay(Circle().strokeBorder(ColorMix("color-brand-success", 55, "transparent"), lineWidth: 1))
                        .overlay(Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.success))
                        .frame(width: 22, height: 22)
                }
                Text(model.completed ? "Completed" : "✓ Complete").font(Metric.font(size: 14, weight: .medium))
                    .foregroundStyle(model.completed ? AnyShapeStyle(Palette.success) : AnyShapeStyle(Color.white))
            }
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(model.completed ? AnyShapeStyle(.clear) : AnyShapeStyle(Palette.success), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.success, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.completed ? "Mark session incomplete" : "Complete session")
    }

    // MARK: Goal hierarchy

    @ViewBuilder private var hierarchy: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("SESSION GOALS").font(Metric.font(size: 12, weight: .bold)).tracking(0.6).foregroundStyle(Palette.textSecondary)
                Spacer()
            }
            if model.goalsViewStale { Text("Showing what this phone kept. Connect to refresh.").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted) }
            if let view = model.goalsView, let tree = view["goal_tree"].present {
                let shown = Set(["automatic_goal_ids", "manual_goal_ids", "session_goal_ids"].flatMap { view[$0]?.array?.compactMap(\.string) ?? [] })
                let rows = Self.rows(tree, shown: shown)
                GoalHierarchyRows(rows: rows, levels: model.levels, edgeState: Self.edgeStates(rows, view: view, model: model)) { _ in
                    path.append(.goals(rootId: model.rootId))
                }
            } else {
                Text("Goals need a connection the first time.")
                    .font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
            }
        }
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
                HStack(alignment: .top, spacing: 12) {
                    GoalIcon(shape: levels.icon(for: row.goal),
                             color: Color(hex: done ? levels.completedColor(dark: dark) : levels.color(for: row.goal, dark: dark)),
                             secondaryColor: Color(hex: done ? levels.completedSecondaryColor(dark: dark) : levels.secondaryColor(for: row.goal, dark: dark)),
                             isSmart: row.goal["is_smart"]?.bool ?? false, size: 16)
                        .frame(width: 16, height: 16)
                        .anchorPreference(key: IconAnchors.self, value: .bounds) { [id: $0] }
                        .padding(.top, 1)
                    Text(row.goal["name"]?.string ?? "").font(Metric.font(size: 15, weight: edgeState[id] == .selected ? .semibold : .regular))
                        .foregroundStyle(Palette.textPrimary).lineHeight(15, 18)
                        .fixedSize(horizontal: false, vertical: true)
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

/// SessionNotesPanel: the session's own notes, newest first, and a box to add one.
struct SessionNotesList: View {
    let model: SessionDetailModel
    let run: (@escaping () async throws -> Void) -> Void
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("Add a session note...", text: $text, axis: .vertical)
                    .inputFont(14).lineLimit(1...4)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(Palette.input, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ThemeColor("color-border-hover"), lineWidth: 1))
                    .onSubmit(send).submitLabel(.send)
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.brand)
                        .frame(width: 38, height: 38)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add note")
            }
            if model.sessionNotes.isEmpty {
                Text("No session notes yet.").font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
            }
            ForEach(model.sessionNotes, id: \.self) { note in
                HStack(alignment: .top) {
                    Text(note["content"]?.string ?? "").font(Metric.font(size: 13)).foregroundStyle(Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button { if let id = note["id"]?.string { run { try await model.deleteNote(id) } } } label: {
                        CloseGlyph().stroke(Palette.textMuted, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                            .frame(width: 10, height: 10).contentShape(Rectangle().inset(by: -15))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete note")
                }
                .padding(10)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
            }
        }
    }

    private func send() {
        let content = text
        text = ""
        run { try await model.addNote(content) }
    }
}

/// The Progress view: which activity, what it compares with, and its past sessions.
struct SessionProgressPane: View {
    let model: SessionDetailModel
    let run: (@escaping () async throws -> Void) -> Void
    @Binding var path: [Route]
    @State private var timeline: CachedRead?
    @State private var showCompare = true

    private var instance: JSONValue? {
        model.selectedInstanceId.flatMap(model.instance) ?? model.orderedInstances.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Select Activity").font(Metric.font(size: 13, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                Menu {
                    ForEach(model.orderedInstances, id: \.self) { candidate in
                        Button(candidate["name"]?.string ?? "") { model.selectedInstanceId = candidate["id"]?.string; model.selectedSetIndex = nil }
                    }
                } label: {
                    HStack {
                        Text(instance?["name"]?.string ?? "No activities").font(Metric.font(size: 16)).foregroundStyle(Palette.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    }
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(Palette.input, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border, lineWidth: 1))
                }
            }
            if let instance {
                ProgressChartCard(model: model, instance: instance)
                compare(instance)
                pastSessions
            }
        }
        .task(id: instance?["id"]?.string.map { "\($0):\(instance?["comparison_context"].map { "\($0)" } ?? "")" }) {
            guard let instance, let read = model.makeProgressTimeline(instance) else { return }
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
        return VStack(alignment: .leading, spacing: 8) {
            Text("Compare with").font(Metric.font(size: 13, weight: .semibold)).foregroundStyle(Palette.textPrimary)
            VStack(alignment: .leading, spacing: 10) {
                Button { showCompare.toggle() } label: {
                    HStack {
                        Text(scope.isEmpty ? "Any session" : scope).font(Metric.font(size: 13, weight: .medium)).foregroundStyle(Palette.textPrimary)
                        Spacer()
                        if let total, let all { Text("\(total) of \(all)").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted) }
                        Image(systemName: showCompare ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .frame(minHeight: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if showCompare {
                    Text("Within").font(Metric.font(size: 12, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    checkRow("Same template", on: sameTemplate, badge: context["template"]?["name"]?.string) {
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
                    Text(mode == "all" ? "Every past session of this activity"
                         : mode == "tags" ? "Past sessions with the chosen tags" : (instance["tags"]?.array ?? []).isEmpty
                            ? "Past sessions with no tags on this activity" : "Past sessions with the same tags")
                        .font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
                }
            }
            .padding(12)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
        }
    }

    private func checkRow(_ title: String, on: Bool, badge: String?, enabled: Bool = true, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                PickerCheck(checked: on).scaleEffect(0.75).frame(width: 15, height: 15)
                Text(title).font(Metric.font(size: 13)).foregroundStyle(enabled ? Palette.textPrimary : Palette.textMuted)
                if let badge {
                    Text(badge).font(Metric.font(size: 11, weight: .medium)).foregroundStyle(Palette.brand).fixedSize()
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(ColorMix("color-brand-primary", 10, "color-bg-card"), in: RoundedRectangle(cornerRadius: 3))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(ColorMix("color-brand-primary", 45, "color-border"), lineWidth: 1))
                        .padding(.leading, 16)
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
        VStack(alignment: .leading, spacing: 8) {
            Text("Past sessions").font(Metric.font(size: 14, weight: .semibold)).foregroundStyle(Palette.textPrimary)
            if let notice = timeline?.staleNotice { Text(notice).font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted) }
            let items = timeline?.value?["items"]?.array ?? []
            if timeline?.value == nil {
                Text(timeline?.failure == nil ? "Loading…" : "Past sessions need a connection the first time.")
                    .font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
            } else if items.isEmpty {
                Text("No past sessions to compare with yet.").font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
            }
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index == 0 { heading("LAST SESSION") }
                if index == 1 { heading("EARLIER SESSIONS") }
                pastCard(item)
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(Metric.font(size: 11, weight: .semibold)).tracking(0.5).foregroundStyle(Palette.textMuted)
    }

    private func pastCard(_ item: JSONValue) -> some View {
        let date = (item["session_date"]?.string ?? item["created_at"]?.string).flatMap(SessionCardContent.parseDate)
        let formatter = DateFormatter()
        formatter.timeZone = model.timeZone
        formatter.dateFormat = "MMM d, yyyy"
        let template = item["session_template_name"]?.string ?? item["session_name"]?.string
        let content = ActivityCardContent(activity: item.object.map { var row = $0; row["type"] = "activity"; return .object(row) } ?? item,
                                          definition: model.definition(for: item), groups: model.groups, stats: nil, rootDeltaMode: nil)
        return Button {
            if let session = item["session_id"]?.string { path.append(.session(rootId: model.rootId, sessionId: session, instanceId: item["id"]?.string)) }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(date.map(formatter.string(from:)) ?? "").font(Metric.font(size: 13, weight: .semibold)).foregroundStyle(Palette.success)
                    Spacer()
                    if let seconds = item["duration_seconds"]?.number, seconds > 0 {
                        Label(MetricValues.clock(seconds), systemImage: "clock").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
                    }
                }
                if let template {
                    Text(template).font(Metric.font(size: 11, weight: .medium)).foregroundStyle(Palette.brand)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(ColorMix("color-brand-primary", 45, "color-border"), lineWidth: 1))
                }
                ForEach(content.sets, id: \.index) { set in
                    Text("#\(set.index + 1)  " + set.metrics.map { "\($0.value)" }.joined(separator: " · "))
                        .font(Metric.font(size: 12)).foregroundStyle(Palette.textSecondary)
                }
                ForEach(content.singleMetrics, id: \.metricId) { metric in
                    Text("\(metric.name): \(metric.value)").font(Metric.font(size: 12)).foregroundStyle(Palette.textSecondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// ProgressChartView: the chosen activity's past sessions as the web's chart draws them, this one
/// standing out.
struct ProgressChartCard: View {
    let model: SessionDetailModel
    let instance: JSONValue
    @State private var read: CachedRead?

    var body: some View {
        let series = read?.value.map(ProgressSeries.init)
        VStack(alignment: .leading, spacing: 8) {
            if let series, series.kind != .none, !series.points.isEmpty {
                Chart(series.points) { point in
                    if series.kind == .trend {
                        LineMark(x: .value("Session", Date(timeIntervalSince1970: point.x)), y: .value(series.yLabel, point.y))
                            .foregroundStyle(Palette.brand.color(dark: false).opacity(0.6))
                        PointMark(x: .value("Session", Date(timeIntervalSince1970: point.x)), y: .value(series.yLabel, point.y))
                            .foregroundStyle(point.current ? Palette.success.color(dark: false) : Palette.brand.color(dark: false))
                            .symbolSize(point.current ? 90 : 30)
                    } else {
                        PointMark(x: .value(series.xLabel, point.x), y: .value(series.yLabel, point.y))
                            .foregroundStyle(point.current ? Palette.success.color(dark: false) : Palette.brand.color(dark: false).opacity(0.7))
                            .symbolSize(point.current ? 90 : 36)
                    }
                }
                // Chart.js scales to the data rather than from zero.
                .chartYScale(domain: .automatic(includesZero: false))
                .modifier(ScatterXScale(scatter: series.kind == .scatter))
                .chartXAxisLabel(series.kind == .scatter ? series.xLabel : "")
                .chartYAxisLabel(series.yLabel)
                .frame(height: 200)
                .accessibilityLabel("\(series.yLabel) over past sessions")
            } else if read?.value == nil {
                Text(read?.failure == nil ? "Loading chart…" : "The chart needs a connection the first time.")
                    .font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
            } else {
                Text("Nothing to chart yet.").font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
            }
        }
        .padding(12)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
        .task(id: instance["id"]?.string) {
            guard let next = model.makeProgressSeries(instance) else { return }
            read = next
            await next.load()
        }
    }
}

private struct ScatterXScale: ViewModifier {
    let scatter: Bool
    func body(content: Content) -> some View {
        if scatter { content.chartXScale(domain: .automatic(includesZero: false)) } else { content }
    }
}
