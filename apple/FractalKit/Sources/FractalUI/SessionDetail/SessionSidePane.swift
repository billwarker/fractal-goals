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
    @State private var showNotes = false
    var onExpandChart: ((JSONValue) -> Void)? = nil
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // .mobilePaneHeader: the view's name (not a heading on the web) and CloseButton "Close panel".
            HStack {
                Text(pane.rawValue).font(Metric.font(size: WebCSS.SessionDetail.mobilePaneTitle.fontSize, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
                Button(action: close) {
                    FGIcon(WebIcons.close).foregroundStyle(Palette.textPrimary)
                        .frame(width: WebCSS.SessionDetail.mobilePaneClose.width, height: WebCSS.SessionDetail.mobilePaneClose.height)
                        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: WebCSS.SessionDetail.mobilePaneClose.borderRadius))
                        .overlay(RoundedRectangle(cornerRadius: WebCSS.SessionDetail.mobilePaneClose.borderRadius)
                            .strokeBorder(Palette.border, lineWidth: WebCSS.SessionDetail.mobilePaneClose.borderWidth))
                }
                .buttonStyle(.plain)
                .touchArea(7, action: close)
                .accessibilityLabel("Close panel")
            }
            .padding(.vertical, WebCSS.SessionDetail.mobilePaneHeader.paddingVertical)
            .padding(.horizontal, WebCSS.SessionDetail.mobilePaneHeader.paddingHorizontal)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: WebCSS.SessionDetail.mobilePaneHeader.borderBottomWidth) }
            switch pane {
            case .details:
                ScrollView {
                    SessionDetailsPane(model: model, run: run, path: $path, showNotes: $showNotes)
                        .padding(Metric.spacing("lg"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                // SessionNotesPanel's .timelineComposer: the composer held at the pane's foot, under a rule.
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if showNotes {
                        SessionNoteComposer(model: model, placeholder: "Add a session note...") { content, attachments in
                            run { try await model.addNote(content, attachments: attachments) }
                        }
                        .padding(.top, Metric.spacing("md")).padding(.horizontal, Metric.spacing("lg")).padding(.bottom, Metric.spacing("lg"))
                        .background(ThemeColor("color-bg-sidebar"))
                        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: SidePaneWeb.hairline) }
                    }
                }
            case .progress:
                SessionProgressPane(model: model, run: run, path: $path, onExpandChart: onExpandChart)
            }
        }
    }
}

/// The Details view: SessionInfoPanel, the completion and Options buttons, then Goal Hierarchy | Session Notes.
struct SessionDetailsPane: View {
    let model: SessionDetailModel
    let run: (@escaping () async throws -> Void) -> Void
    @Binding var path: [Route]
    @Binding var showNotes: Bool
    @State private var options = false
    @State private var confirmingDelete = false
    @State private var adjustingScope = false
    @State private var addingSubGoalFor: String?
    @State private var subGoalName = ""
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SessionInfoPanel(model: model, run: run)
            // .sidebarActions: 16 under the panel, 24 above the divider.
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                HStack(spacing: Metric.spacing("sm")) {
                    completion
                    Button { options = true } label: {
                        FGText("Options", tone: .brand, weight: .medium)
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
            .padding(.top, Metric.spacing("lg"))
            Rectangle().fill(Palette.border).frame(height: SidePaneWeb.hairline).padding(.top, Metric.spacing("xl"))
            detailsPanelToggle.padding(.top, Metric.spacing("lg"))
            if showNotes {
                SessionNotesList(model: model, run: run).padding(.top, SidePaneWeb.notesTopPad)
            } else {
                // .detailsGoalHierarchy: aligns "adjust scope" and the goal list below the segmented toggle.
                hierarchy.padding(.top, SidePaneWeb.hierarchySectionTopPad)
            }
        }
        // SessionOptionsModal, as the web shows it, not a system action sheet.
        .fgModal(isPresented: $options) {
            SessionOptionsSheet(model: model, run: run, duplicate: {
                run {
                    if let id = try await model.duplicateSession() {
                        Haptics.add()
                        swapPage { path.append(.session(rootId: model.rootId, sessionId: id)) }
                    }
                }
            }, delete: { confirmingDelete = true })
        }
        .alert("Delete this session?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) {
                run {
                    try await model.deleteSession()
                    Haptics.destructive()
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

    /// SessionCompletionButton: "Complete" filled green, or "Completed" with its check once done.
    private var completion: some View {
        Button { run { try await model.setCompleted(!model.completed); Haptics.add() } } label: {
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
        // CompletionButton: named by its text, pressed once done (its title says what a tap does).
        .accessibilityAddTraits(model.completed ? .isSelected : [])
        .accessibilityHint(model.completed ? "Mark Session Incomplete" : "Mark Session Complete")
    }

    /// .detailsPanelToggle: Goal Hierarchy | Session Notes on a faint tray, the open one on the card.
    private var detailsPanelToggle: some View {
        HStack(spacing: Metric.spacing("xs")) {
            ForEach([(false, "Goal Hierarchy"), (true, "Session Notes")], id: \.0) { notes, label in
                let on = showNotes == notes
                Button { showNotes = notes } label: {
                    FGText(label, size: .sm, tone: on ? .primary : .secondary, weight: .semibold)
                        .padding(.vertical, Metric.spacing("xs")).padding(.horizontal, SidePaneWeb.toggleButtonPadH)
                        .frame(maxWidth: .infinity, minHeight: SidePaneWeb.toggleButtonHeight)
                        .background(on ? AnyShapeStyle(Palette.card) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(Metric.spacing("2xs"))
        .background(ColorMix("color-bg-secondary", 72, "color-bg-app"), in: RoundedRectangle(cornerRadius: SidePaneWeb.trayRadius))
        .overlay(RoundedRectangle(cornerRadius: SidePaneWeb.trayRadius).strokeBorder(ColorMix("color-border", 45, "transparent"), lineWidth: SidePaneWeb.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Details view")
    }

    // MARK: Goal hierarchy

    @ViewBuilder private var hierarchy: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            // HierarchySection: .contextLabel and .editLink ("adjust scope", lower case), on one baseline.
            HStack(alignment: .firstTextBaseline) {
                // HierarchySection's label: "Goals: <activity>" while an activity (a circuit member too) is chosen.
                Text(Self.hierarchyLabel(model).uppercased()).font(Metric.font("2xs", weight: .semibold)).tracking(0.5)
                    .foregroundStyle(ThemeColor("color-text-tertiary"))
                    .padding(.leading, Metric.spacing("2xs"))
                Spacer()
                // onAdjustScope: while no activity is chosen (the web's side pane is never read-only here).
                if model.selectedInstanceId == nil {
                    Button { adjustingScope = true } label: {
                        Text("adjust scope").font(Metric.font("2xs", weight: .medium)).foregroundStyle(ThemeColor("color-text-tertiary"))
                    }
                    .buttonStyle(.plain)
                    .touchArea(15) { adjustingScope = true }
                    .accessibilityLabel("Adjust scope")
                }
            }
            if model.goalsViewStale { FGText("Showing what this phone kept. Connect to refresh.", size: .xs, tone: .muted) }
            if let view = model.effectiveGoalsView, let tree = view["goal_tree"].present {
                let shown = Set(["automatic_goal_ids", "manual_goal_ids", "session_goal_ids"].flatMap { view[$0]?.array?.compactMap(\.string) ?? [] })
                let rows = Self.rows(tree, shown: shown)
                let scopedId = model.scopedGoal?["id"]?.string
                // useGoalHierarchyHighlights: a goal's icon scopes the session's activities to it, or clears that.
                FGGoalHierarchy(rows: rows, levels: model.levels, edgeState: Self.edgeStates(rows, view: view, model: model),
                                variant: .session,
                                showGoalHighlightHalo: scopedId != nil,
                                highlightedIds: scopedId.map { [$0] } ?? [],
                                open: { id in path.append(.goal(rootId: model.rootId, goalId: id)) },
                                onGoalIconClick: { id in
                                    guard let goal = model.goals[id] ?? rows.first(where: { $0.goal["id"]?.string == id })?.goal else { return }
                                    Task { await model.toggleGoalScope(goal) }
                                },
                                getGoalIconActionLabel: { goal in
                                    let name = goal["name"]?.string ?? "goal"
                                    return goal["id"]?.string == scopedId ? "Clear activity scope for \(name)" : "Scope activities to \(name)"
                                },
                                addSubGoal: { id in subGoalName = ""; addingSubGoalFor = id })
                    .padding(.top, SidePaneWeb.hierarchyTopPad)
            } else {
                Text("Goals need a connection the first time.")
                    .font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            }
        }
        .task(id: "\(model.instances.count)-\(model.session?["updated_at"]?.string ?? "")") {
            await model.reloadGoalsView()
        }
        .fgModal(isPresented: $adjustingScope) {
            let currentIds = model.manualGoalIds
            let lockedIds = model.effectiveGoalsView?["automatic_goal_ids"]?.array?.compactMap(\.string) ?? []
            let fromModel = model.goals.isEmpty ? [] : GoalTree(rootId: model.rootId, goals: Array(model.goals.values), levels: model.levels).nodes.map { ($0.goal, $0.depth) }
            let allRows = fromModel.isEmpty ? (model.effectiveGoalsView?["goal_tree"].map { Self.allTreeOptions($0) } ?? []) : fromModel
            FGGoalPickerModal(variant: .associate, title: "Adjust Session Goal Scope", options: allRows,
                              levels: model.levels, initial: currentIds, lockedGoalIds: lockedIds,
                              lockedGoalLabel: "Included by session activities",
                              lockedGoalLegend: "Included automatically through this session's activities and cannot be removed.",
                              initialHideCompleted: true,
                              apply: { chosen in
                run {
                    try await model.updateSessionScope(goalIds: chosen)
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
                    try await model.createSubGoal(name: trimmed, parentId: parentId)
                    Haptics.add()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// HierarchySection.jsx: "Goals: <name>" for the chosen activity's definition, else "Session Goals".
    static func hierarchyLabel(_ model: SessionDetailModel) -> String {
        guard let instance = model.selectedInstanceId.flatMap(model.instance) else { return "Session Goals" }
        let definitionId = instance["activity_definition_id"]?.string
        let name = definitionId.flatMap { model.definitions[$0]?["name"]?.string }
            ?? instance["name"]?.string ?? instance["definition_name"]?.string
        return name.map { "Goals: \($0)" } ?? "Session Goals"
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
    static func edgeStates(_ rows: [FGGoalHierarchy<EmptyView>.Row], view: JSONValue, model: SessionDetailModel) -> [String: FGGoalHierarchy<EmptyView>.Edge] {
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
        // sessionGoalScope.instanceGoalIds: an instance counts for its definition's (and group's) goals and
        // its own one-off links.
        let instanceGoals = { (instance: JSONValue) -> Set<String> in
            goalsFor(instance["activity_definition_id"]?.string.map { [$0] } ?? [])
                .union(instance["associated_goal_ids"]?.array?.compactMap(\.string) ?? [])
        }
        let instances = model.instances.filter { $0["deleted_at"]?.string == nil }
        let evidence = withAncestors(instances.reduce(into: Set<String>()) { $0.formUnion(instanceGoals($1)) })
        let completed = withAncestors(instances.filter { $0["completed"]?.bool == true }.reduce(into: Set<String>()) { $0.formUnion(instanceGoals($1)) })
        let selected = model.selectedInstanceId.flatMap(model.instance).map { withAncestors(instanceGoals($0)) } ?? []
        var states: [String: FGGoalHierarchy<EmptyView>.Edge] = [:]
        for row in rows {
            guard let id = row.goal["id"]?.string else { continue }
            states[id] = selected.contains(id) ? .selected : completed.contains(id) ? .completed : evidence.contains(id) ? .solid : .dashed
        }
        return states
    }

    /// The tree's goals this session reaches (and the goals above them), in order, with each row's
    /// parent for its connector.
    static func rows(_ tree: JSONValue, shown: Set<String>) -> [FGGoalHierarchy<EmptyView>.Row] {
        func keep(_ node: JSONValue) -> Bool {
            shown.contains(node["id"]?.string ?? "") || (node["children"]?.array ?? []).contains(where: keep)
        }
        var rows: [FGGoalHierarchy<EmptyView>.Row] = []
        func visit(_ node: JSONValue, depth: Int, parent: String?) {
            rows.append(.init(goal: node, depth: depth, parentId: parent))
            for child in (node["children"]?.array ?? []).filter(keep) { visit(child, depth: depth + 1, parent: node["id"]?.string) }
        }
        if keep(tree) { visit(tree, depth: 0, parent: nil) }
        return rows
    }
}

/// SessionNotesPanel: a box to add a session note, notes carried in from earlier sessions, then the
/// session's own, newest first.
struct SessionNotesList: View {
    let model: SessionDetailModel
    let run: (@escaping () async throws -> Void) -> Void

    var body: some View {
        let carried = SessionDetailModel.carried(model.carriedNotes, sessionId: model.sessionId)
        let combined: [JSONValue] = (model.sessionNotes + model.previousSessionNotes).sorted {
            ($0["created_at"]?.string ?? "") > ($1["created_at"]?.string ?? "")
        }
        let count = carried.count + combined.count
        // .timelinePanel: the notes (.timelineSection), then the composer below them (.timelineComposer).
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                FGText("Session Notes\(count > 0 ? " (\(count))" : "")", size: .sm, weight: .bold)
                if count == 0 {
                    Text("No session notes yet").font(Metric.font("sm")).italic().foregroundStyle(Palette.textMuted)
                        .frame(maxWidth: .infinity).padding(SidePaneWeb.emptyPadding)
                } else {
                    VStack(alignment: .leading, spacing: SidePaneWeb.noteGap) {
                        ForEach(carried, id: \.self) { note in SessionNoteRow(model: model, note: note, carried: true, run: run) }
                        ForEach(combined, id: \.self) { note in
                            SessionNoteRow(model: model, note: note, past: note["is_past"]?.bool == true, run: run)
                        }
                    }
                }
            }
            .padding(.bottom, SidePaneWeb.sectionBottom)
        }
    }
}

/// The Progress view: pinned Select Activity picker at top, then chart, compare controls, and past sessions.
struct SessionProgressPane: View {
    let model: SessionDetailModel
    let run: (@escaping () async throws -> Void) -> Void
    @Binding var path: [Route]
    var onExpandChart: ((JSONValue) -> Void)? = nil
    @State private var timeline: CachedRead?
    @State private var showCompare = true
    @State private var pickingSpecificTags = false
    @State private var historyLimit = 20
    /// Whether the compare card has scrolled wholly above the pane's top, so its bar docks there.
    @State private var compareScrolledPast = false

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
            // .timelineSelector: "Select Activity" (sm, bold) over the select, 6 apart; no rule under it.
            VStack(alignment: .leading, spacing: SidePaneWeb.selectorGap) {
                FGText("Select Activity", size: .sm, weight: .bold)
                FGSelect(label: nil,
                         options: activityOptions.isEmpty ? [("", selectedActivityName)] : activityOptions.map { ($0.id, $0.name) },
                         selection: Binding(get: { instance?["id"]?.string ?? "" }, set: { id in
                             guard !id.isEmpty else { return }
                             model.selectActivity(id)
                         }),
                         extraVerticalPadding: SidePaneWeb.selectExtraPadV)
            }
            .padding(.horizontal, Metric.spacing("lg")).padding(.top, Metric.spacing("md"))

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
                        if let instance {
                            ProgressChartCard(model: model, instance: instance, onExpand: onExpandChart)
                            compare(instance)
                                .id(Self.compareAnchor)
                                .onGeometryChange(for: Bool.self, of: { $0.frame(in: .named(Self.scrollSpace)).maxY <= 0 }) {
                                    compareScrolledPast = $0
                                }
                            pastSessions
                        } else {
                            Text("Select an activity to view previous sessions")
                                .font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
                        }
                    }
                    .padding(Metric.spacing("lg"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .coordinateSpace(.named(Self.scrollSpace))
                // .compareDock: the comparison in one line over the history; it takes no space, so the list never moves.
                .overlay(alignment: .top) {
                    if compareScrolledPast, let instance {
                        compareBar(instance) {
                            showCompare = true
                            withAnimation { proxy.scrollTo(Self.compareAnchor, anchor: .top) }
                        }
                        .padding(.horizontal, Metric.spacing("lg")).padding(.bottom, Metric.spacing("sm"))
                        .background(ThemeColor("color-bg-sidebar"))
                        .transition(.opacity.combined(with: .offset(y: -SidePaneWeb.dockInOffset)))
                    }
                }
                .animation(.easeOut(duration: SidePaneWeb.dockInDuration), value: compareScrolledPast)
            }
        }
        .task(id: instance?["id"]?.string.map { "\($0):\(historyLimit):\(instance?["comparison_context"].map { "\($0)" } ?? "")" }) {
            guard let instance, let read = model.makeProgressTimeline(instance, limit: historyLimit) else { return }
            timeline = read
            await read.load()
        }
    }

    private static let compareAnchor = "progress-compare"
    private static let scrollSpace = "progress-scroll"

    /// describeComparison: the comparison's scope, its match count, and the tags it compares.
    private func describe(_ instance: JSONValue) -> (scope: String, count: String?, tags: [JSONValue], summary: String) {
        let context = instance["comparison_context"] ?? [:]
        let mode = context["mode"]?.string ?? "same_tags"
        let sameTemplate = context["same_template"]?.bool == true
        let sameDay = context["same_program_day"]?.bool == true
        let scope = [sameDay ? "Same day" : nil, sameTemplate ? "Same template" : nil].compactMap { $0 }.joined(separator: " | ")
        let narrowed = mode != "all" || sameTemplate || sameDay
        let total = Int(timeline?.value?["total"]?.number ?? 0)
        let all = Int(timeline?.value?["total_all"]?.number ?? 0)
        let tags = mode == "tags" ? context["tags"]?.array ?? [] : mode == "same_tags" ? instance["tags"]?.array ?? [] : []
        return (scope.isEmpty ? "Any session" : scope,
                timeline?.value == nil ? nil : narrowed ? "\(total) of \(all)" : "\(all) past",
                tags, mode == "all" ? "All history" : "Untagged sessions")
    }

    /// The compared tags, or what stands for them.
    @ViewBuilder private func compareSummary(_ described: (scope: String, count: String?, tags: [JSONValue], summary: String)) -> some View {
        if described.tags.isEmpty {
            FGText(described.summary, size: .xs).lineLimit(1)
        } else {
            TagBadges(tags: described.tags)
        }
    }

    /// ProgressCompareBar: the comparison in one line, docked over the history once the widget has
    /// scrolled away. Tapping it brings the widget back, open.
    private func compareBar(_ instance: JSONValue, expand: @escaping () -> Void) -> some View {
        let described = describe(instance)
        return Button(action: expand) {
            HStack(spacing: Metric.spacing("sm")) {
                FGText(described.scope, size: .xs, tone: .secondary, weight: .bold).lineLimit(1).fixedSize()
                compareSummary(described).frame(maxWidth: .infinity, alignment: .leading).clipped()
                if let count = described.count { FGText(count, size: .xs, tone: .muted).fixedSize() }
                Image(systemName: "chevron.down").font(Metric.font(size: SidePaneWeb.chevronSize, weight: .semibold))
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .buttonStyle(CompareDockStyle())
        .accessibilityLabel("Compare with: \(described.scope). Show comparison")
    }

    /// ProgressCompareControls: Any session / Same template / Same program day, and Same tags,
    /// Specific tags or All history.
    private func compare(_ instance: JSONValue) -> some View {
        let context = instance["comparison_context"] ?? [:]
        let mode = context["mode"]?.string ?? "same_tags"
        let sameTemplate = context["same_template"]?.bool == true
        let sameDay = context["same_program_day"]?.bool == true
        let described = describe(instance)
        return VStack(alignment: .leading, spacing: SidePaneWeb.chartGap) {
            Text("Compare with").font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 10) {
                Button { showCompare.toggle() } label: {
                    HStack(spacing: Metric.spacing("sm")) {
                        FGText(described.scope, size: .xs, tone: .secondary, weight: .bold).lineLimit(1)
                        Spacer()
                        if let count = described.count { FGText(count, size: .xs, tone: .muted) }
                        Image(systemName: showCompare ? "chevron.up" : "chevron.down").font(Metric.font(size: SidePaneWeb.chevronSize, weight: .semibold))
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .padding(.vertical, Metric.spacing("2xs")).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(showCompare ? "Expanded" : "Collapsed")
                if !showCompare {
                    Rectangle().fill(ColorMix("color-border", SidePaneWeb.dividerMix, "transparent")).frame(height: SidePaneWeb.hairline)
                    compareSummary(described)
                }
                if showCompare {
                    Text("Within").font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    VStack(alignment: .leading, spacing: SidePaneWeb.chartGap) {
                        checkRow("Same template", on: sameTemplate, badge: context["template"]?["name"]?.string,
                                 badgeColor: context["template"]?["template_color"]?.string ?? context["template"]?["color"]?.string ?? model.templateColor) {
                            run { try await model.setComparison(instance, mode: mode, sameTemplate: !sameTemplate, sameProgramDay: sameDay) }
                        }
                        checkRow("Same program day", on: sameDay, badge: context["program_day"]?["name"]?.string,
                                 enabled: context["program_day"].present != nil) {
                            run { try await model.setComparison(instance, mode: mode, sameTemplate: sameTemplate, sameProgramDay: !sameDay) }
                        }
                    }
                    // .compareModes: three radios as segments on the input's background; the chosen one on the card.
                    HStack(spacing: Metric.spacing("xs")) {
                        ForEach([("same_tags", "Same tags"), ("tags", "Specific tags"), ("all", "All history")], id: \.0) { value, label in
                            let on = mode == value
                            Button {
                                guard !on else { return }
                                run { try await model.setComparison(instance, mode: value, sameTemplate: sameTemplate, sameProgramDay: sameDay) }
                            } label: {
                                FGText(label, size: .xs, tone: on ? .primary : .secondary, weight: .semibold)
                                    .multilineTextAlignment(.center)
                                    .padding(.vertical, Metric.spacing("xs")).padding(.horizontal, SidePaneWeb.modePadH)
                                    .frame(maxWidth: .infinity, minHeight: SidePaneWeb.modeHeight)
                                    .background(on ? AnyShapeStyle(Palette.card) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                    .overlay { if on { RoundedRectangle(cornerRadius: Metric.radius("sm")).stroke(Palette.border, lineWidth: 1) } }
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)
                        }
                    }
                    .padding(Metric.spacing("2xs"))
                    .background(Palette.input, in: RoundedRectangle(cornerRadius: SidePaneWeb.trayRadius))
                    .overlay(RoundedRectangle(cornerRadius: SidePaneWeb.trayRadius).strokeBorder(Palette.border, lineWidth: SidePaneWeb.hairline))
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
            .padding(.vertical, SidePaneWeb.chartPadTop)
            .padding(.horizontal, Metric.spacing("md"))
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
                        FeedTemplateBadge(name: badge, color: badgeColor).fixedSize()
                            .padding(.leading, Metric.spacing("sm"))
                    } else {
                        FGText(badge, size: .xs, tone: .muted).lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: SidePaneWeb.checkRowMinHeight, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        // A checkbox on the web.
        .accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)
    }

    /// The past sessions list: the last one, then earlier ones.
    @ViewBuilder private var pastSessions: some View {
        VStack(alignment: .leading, spacing: SidePaneWeb.chartGap) {
            Text("Past sessions").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
            if let notice = timeline?.staleNotice { FGText(notice, size: .xs, tone: .muted) }
            let items = timeline?.value?["items"]?.array ?? []
            if timeline?.value == nil {
                Text(timeline?.failure == nil ? "Loading…" : "Past sessions need a connection the first time.")
                    .font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            } else if items.isEmpty {
                FGText("No past sessions to compare with yet.", size: .sm, tone: .muted)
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
        Text(text).font(Metric.font("2xs")).tracking(0.5).foregroundStyle(Palette.textMuted)
    }

    /// ActivityTimeline's card, as the Progress pane shows it: no links (it passes no getSessionHref).
    private func pastCard(_ item: JSONValue) -> some View {
        let definition = model.definition(for: item) ?? instance.flatMap(model.definition(for:))
        return ActivityTimelineCard(instance: item, definition: definition, progress: item["progress_comparison"].present,
                                    timeZone: model.timeZone, variant: .default,
                                    deltaMode: ActivityCardContent.deltaMode(definition: definition, root: nil))
    }
}

/// ProgressChartView: the chosen activity's past sessions as the web's chart draws them, with chart
/// settings (instance.progress-chart), goal threshold lines, and an expanded modal view.
struct ProgressChartCard: View {
    let model: SessionDetailModel
    let instance: JSONValue
    var height: CGFloat? = 200
    var expandable = true
    var onGrid = false
    var onExpand: ((JSONValue) -> Void)? = nil
    @State private var read: CachedRead?
    @State private var showSettings = false
    @State private var showGoalLines = true
    @State private var forcedKind: String = "auto"
    @State private var expanded = false
    /// Where the plot sits on the page grid when expanded (pageGridSnap).
    @State private var snap = GridSnapLayout()
    /// The session touched or dragged to in the expanded chart, shown in a tooltip.
    @State private var selectedPoint: Int?

    /// The goals on this activity (GET goals/conditions), marked on the chart as in Analytics.
    @State private var goals: CachedRead?

    /// The goals a single point on this chart can show, on the axes it plots (ProgressChartView hands
    /// ScatterPlot and MetricTrendsChart the activity's goals).
    private func markers(drawTrend: Bool) -> [GoalMarkers.Marker] {
        guard showGoalLines, let settings = read?.value?["chart_settings"] else { return [] }
        var scales: [String: String] = [:]
        if drawTrend {
            let plotted = settings["kind"]?.string == "activity_trend"
                ? (settings["trend_series"]?.string == "yield" ? "yield" : settings["metric_id"]?.string)
                : settings["y_metric_id"]?.string ?? settings["x_metric_id"]?.string
            if let plotted { scales[plotted] = "y" }
        } else {
            if let x = settings["x_metric_id"]?.string { scales[x] = "x" }
            if let y = settings["y_metric_id"]?.string { scales[y] = "y" }
        }
        return GoalMarkers.markers(goals?.value?["goals"]?.array ?? [], scaleByMetricId: scales,
                                   setsHandling: settings["set_aggregation"]?.string ?? "top")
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

    /// The touched session: a rule through it on a line over time, and its tooltip.
    @ChartContentBuilder private func selectionMarks(_ series: ProgressSeries, drawTrend: Bool, color: Color) -> some ChartContent {
        if let selectedPoint, series.points.indices.contains(selectedPoint) {
            let point = series.points[selectedPoint]
            let tip = ChartTooltip(title: ChartTooltip.title(point.date, timeZone: model.timeZone), lines: drawTrend
                ? ["\(series.yLabel): \(ProgressAggregations.format(point.y))"]
                : ["\(series.xLabel): \(ProgressAggregations.format(point.x))", "\(series.yLabel): \(ProgressAggregations.format(point.y))"])
            if drawTrend {
                RuleMark(x: .value("Session", selectedPoint))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: SidePaneWeb.hairline))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) { tip }
            } else {
                PointMark(x: .value(series.xLabel, point.x), y: .value(series.yLabel, point.y))
                    .symbolSize(0)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) { tip }
            }
        }
    }

    private func shortDate(_ date: Date?) -> String {
        guard let date else { return "" }
        let formatter = DateFormatter()
        formatter.timeZone = model.timeZone
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }

    /// Chart.js's linear scale around the values: a single value gets half a unit either side.
    private func scatterDomain(_ values: [Double]) -> ClosedRange<Double> {
        let low = values.min() ?? 0, high = values.max() ?? 1
        if low == high { return (low - 0.5)...(high + 0.5) }
        let pad = (high - low) * 0.1
        return (low - pad)...(high + pad)
    }

    private func yDomain(points: [ProgressSeries.Point], marked: [Double]) -> ClosedRange<Double> {
        let allValues = points.map(\.y) + marked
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

    private func goalDomain(_ line: ProgressSeries.GoalLine) -> ClosedRange<Double> {
        let vals = line.points.map(\.y) + (line.threshold.map { [$0] } ?? [])
        let low = vals.min() ?? 0
        let high = vals.max() ?? 10
        if low == high { return (low - 1)...(high + 1) }
        let pad = (high - low) * 0.1
        return max(0, (low - pad).rounded(.down))...(high + pad).rounded(.up)
    }

    private func goalOpSymbol(_ op: String?) -> String {
        switch op {
        case ">=": return "≥"
        case "<=": return "≤"
        case "==": return "="
        default: return op ?? "≥"
        }
    }

    /// Chart settings (Auto / Trend / Scatter, goal lines), in the header or, on the page grid, the corner.
    private var settingsButton: some View {
        Button { showSettings.toggle() } label: {
            Image(systemName: "slider.horizontal.3").font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Chart settings")
    }

    /// CompactChartFrame's caption: what's plotted and over how many sessions.
    private func caption(_ series: ProgressSeries, drawTrend: Bool) -> String? {
        let sessions = "\(series.points.count) session\(series.points.count == 1 ? "" : "s")"
        if series.kind == .goal { return sessions }
        guard series.kind != .none, !series.points.isEmpty else { return nil }
        let what = drawTrend ? (series.seriesName.isEmpty ? series.yLabel : series.seriesName) : "\(series.yLabel) vs \(series.xLabel)"
        return "\(what) · \(sessions)"
    }

    private func evenTicks(_ domain: ClosedRange<Double>, count: Int) -> [Double] {
        let steps = max(1, count - 1)
        let span = domain.upperBound - domain.lowerBound
        return (0...steps).map { domain.lowerBound + (span * Double($0) / Double(steps)) }
    }

    @ViewBuilder private func goalChartBody(series: ProgressSeries, gridColor: Color, axisTextColor: Color) -> some View {
        let palette = [Color(hex: "#3b82f6"), Color(hex: "#22c55e"), Color(hex: "#f59f4d")]
        let primary = series.goalLines[0]
        let secondary = series.goalLines.count > 1 ? series.goalLines[1] : nil
        let primaryRange = goalDomain(primary)
        // On the page grid the ticks are fitted to the plot's height (snap.yTicks), and bound the scale.
        let yTickValues = onGrid ? (snap.yTicks ?? evenTicks(primaryRange, count: 5)) : evenTicks(primaryRange, count: 3)
        let pDomain = onGrid ? yTickValues.first!...yTickValues.last! : primaryRange
        let sDomain = secondary.map(goalDomain) ?? pDomain
        let pSpan = max(0.0001, pDomain.upperBound - pDomain.lowerBound)
        let sSpan = max(0.0001, sDomain.upperBound - sDomain.lowerBound)
        let mapToPrimary = { (v: Double) -> Double in
            pDomain.lowerBound + ((v - sDomain.lowerBound) / sSpan) * pSpan
        }
        let mapToSecondary = { (v: Double) -> Double in
            sDomain.lowerBound + ((v - pDomain.lowerBound) / pSpan) * sSpan
        }
        let ticks = trendTickIndices(count: series.points.count)
        let indexById = Dictionary(series.points.enumerated().map { ($1.instanceId, $0) }, uniquingKeysWith: { a, _ in a })

        VStack(alignment: .leading, spacing: SidePaneWeb.chartCaptionGap) {
            Chart {
                ForEach(Array(series.goalLines.enumerated()), id: \.element.id) { lineIdx, line in
                    let color = palette[lineIdx % palette.count]
                    let isSecond = lineIdx == 1
                    ForEach(line.points) { pt in
                        if let xIdx = indexById[pt.instanceId] {
                            let yVal = isSecond ? mapToPrimary(pt.y) : pt.y
                            LineMark(x: .value("Session", xIdx), y: .value(line.label, yVal), series: .value("Series", line.id))
                                .foregroundStyle(color)
                                .lineStyle(StrokeStyle(lineWidth: SidePaneWeb.goalLineWidth))
                            PointMark(x: .value("Session", xIdx), y: .value(line.label, yVal))
                                .symbol(.circle)
                                .symbolSize(CGSize(width: pt.current ? SidePaneWeb.currentDotSize : SidePaneWeb.goalDotSize,
                                                   height: pt.current ? SidePaneWeb.currentDotSize : SidePaneWeb.goalDotSize))
                                .foregroundStyle(pt.current ? Color(hex: "#06b6d4") : color)
                        }
                    }
                    if showGoalLines, let threshold = line.threshold {
                        let yVal = isSecond ? mapToPrimary(threshold) : threshold
                        RuleMark(y: .value(line.label, yVal))
                            .foregroundStyle(color.opacity(0.75))
                            .lineStyle(StrokeStyle(lineWidth: SidePaneWeb.goalLineWidth, dash: [5, 4]))
                    }
                }
                if let selectedPoint, series.points.indices.contains(selectedPoint) {
                    let point = series.points[selectedPoint]
                    let lines = series.goalLines.compactMap { line -> String? in
                        guard let value = line.points.first(where: { $0.instanceId == point.instanceId })?.y else { return nil }
                        return "\(line.label): \(ProgressAggregations.format(value))\(line.unit.isEmpty ? "" : " \(line.unit)")"
                    }
                    RuleMark(x: .value("Session", selectedPoint))
                        .foregroundStyle(axisTextColor)
                        .lineStyle(StrokeStyle(lineWidth: SidePaneWeb.hairline))
                        .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            ChartTooltip(title: ChartTooltip.title(point.date, timeZone: model.timeZone), lines: lines)
                        }
                }
            }
            .chartYScale(domain: pDomain)
            .chartPlotStyle { plot in
                plot.frame(width: snap.plotSize?.width, height: snap.plotSize?.height)
                .overlay(alignment: .leading) {
                    if onGrid { Rectangle().fill(axisTextColor.opacity(SidePaneWeb.axisOpacity)).frame(width: SidePaneWeb.hairline) }
                }
                .overlay(alignment: .bottom) {
                    if onGrid { Rectangle().fill(axisTextColor.opacity(SidePaneWeb.axisOpacity)).frame(height: SidePaneWeb.hairline).offset(y: SidePaneWeb.hairline) }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: yTickValues) { value in
                    if !onGrid {
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75)).foregroundStyle(gridColor)
                    }
                    AxisValueLabel {
                        if let num = value.as(Double.self) {
                            FGText(ProgressAggregations.format(num.rounded()), size: .xxs, tone: .muted)
                                .foregroundStyle(palette[0])
                        }
                    }
                }
                if secondary != nil {
                    AxisMarks(position: .trailing, values: yTickValues) { value in
                        AxisValueLabel {
                            if let num = value.as(Double.self) {
                                FGText(ProgressAggregations.format((mapToSecondary(num) * 10).rounded() / 10), size: .xxs, tone: .muted)
                                    .foregroundStyle(palette[1])
                            }
                        }
                    }
                }
            }
            .modifier(TrendXAxis(drawTrend: true, points: series.points, ticks: ticks,
                                 gridColor: gridColor, textColor: axisTextColor, showGrid: !onGrid, formatDate: shortDate))
            .chartScrubbing($selectedPoint, count: series.points.count, alongX: true, enabled: !expandable) { proxy, index in
                proxy.position(for: (index, pDomain.lowerBound))
            }
            .gridSnapped(snap, key: "goal:\(series.points.count):\(series.goalLines.count)",
                         xSegments: max(series.points.count - 1, 1), yRange: primaryRange)
            .frame(maxHeight: .infinity)
            .accessibilityLabel("\(series.title), \(series.points.count) sessions")

            HStack(spacing: Metric.spacing("sm")) {
                ForEach(Array(series.goalLines.enumerated()), id: \.element.id) { idx, line in
                    HStack(spacing: Metric.spacing("2xs")) {
                        Circle().fill(palette[idx % palette.count])
                            .frame(width: SidePaneWeb.legendDotSize, height: SidePaneWeb.legendDotSize)
                        let targetText = line.threshold.map { " · goal \(goalOpSymbol(line.op)) \(ProgressAggregations.format($0))\(line.unit.isEmpty ? "" : " \(line.unit)")" } ?? ""
                        FGText("\(line.label)\(targetText)", size: .xxs, tone: .muted).lineLimit(1)
                    }
                }
                if !onGrid {
                    FGText("· \(series.points.count) session\(series.points.count == 1 ? "" : "s")", size: .xxs, tone: .muted).lineLimit(1)
                }
            }
        }
        .frame(height: expandable ? SidePaneWeb.compactChartHeight : height)
        .frame(maxHeight: expandable ? nil : .infinity)
    }

    var body: some View {
        let series = read?.value.map(ProgressSeries.init)
        let drawTrend = forcedKind == "trend" || (forcedKind == "auto" && series?.kind == .trend)
        let dark = scheme == .dark
        let lineColor = Palette.brand.color(dark: dark)
        let cardFill = onGrid ? Palette.appBackground.color(dark: dark) : Palette.card.color(dark: dark)
        let gridColor = Palette.border.color(dark: dark).opacity(0.6)
        let axisTextColor = Palette.textMuted.color(dark: dark)
        let heading = (series?.title.isEmpty == false ? series?.title : nil) ?? "Progress Chart"

        VStack(alignment: .leading, spacing: SidePaneWeb.chartGap) {
            // On the page grid the expanded frame's header carries the title and caption (ExpandedProgressChart).
            if !onGrid {
                HStack(spacing: Metric.spacing("sm")) {
                    // .progressChartHeader: xs, bold, secondary, clear of the corner's icon.
                    FGText(heading, size: .xs, tone: .secondary, weight: .bold)
                        .padding(.trailing, SidePaneWeb.chartHeaderClearance)
                    Spacer()
                    if !expandable { settingsButton }
                }
            }
            if showSettings && !expandable {
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    ToggleTabs(items: [("auto", "Auto"), ("trend", "Trend"), ("scatter", "Scatter")], value: $forcedKind, compact: true)
                    Toggle("Show goals on the chart", isOn: $showGoalLines)
                        .toggleStyle(CheckboxStyle())
                        .font(Metric.font("xs"))
                }
                .padding(Metric.spacing("sm"))
                .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            }
            if let series, series.kind == .goal, !series.goalLines.isEmpty, series.goalLines.contains(where: { !$0.points.isEmpty }) {
                goalChartBody(series: series, gridColor: gridColor, axisTextColor: axisTextColor)
            } else if let series, series.kind != .none, !series.points.isEmpty {
                let indexed = Array(series.points.enumerated())
                let ticks = trendTickIndices(count: series.points.count)
                let marked = markers(drawTrend: drawTrend)
                // Over sessions a goal stands at the latest one; on a scatter, at its x rule or the far edge.
                let ys = series.points.map(\.y), xs = series.points.map(\.x)
                let yEdge = (ys + marked.flatMap { $0.rules.filter { $0.scaleID == "y" }.map(\.value) }).max() ?? 0
                let xEdge = (xs + marked.flatMap { $0.rules.filter { $0.scaleID == "x" }.map(\.value) }).max() ?? 0
                let trendMarks = GoalMarkPlacement<Int>.place(marked, x: { $0 == nil ? max(series.points.count - 1, 0) : nil }, yEdge: yEdge)
                let scatterMarks = GoalMarkPlacement<Double>.place(marked, x: { $0?.value ?? xEdge }, yEdge: yEdge)
                let markedYs = drawTrend ? trendMarks.map(\.y) : scatterMarks.map(\.y)
                let domain = yDomain(points: series.points, marked: markedYs)
                let natural = drawTrend ? domain : scatterDomain(ys + markedYs)
                // On the page grid the ticks are round values that bound the data, one segment per run of cells.
                let yTicks = onGrid ? (snap.yTicks ?? GridSnap.niceTicks(natural.lowerBound, natural.upperBound, maxCount: ExpandedChartWeb.tickCount)) : nil
                let xValues = xs + (drawTrend ? [] : scatterMarks.map(\.x))
                let xTicks = onGrid && !drawTrend && !xValues.isEmpty
                    ? GridSnap.niceTicks(xValues.min()!, xValues.max()!, maxCount: ExpandedChartWeb.tickCount) : nil
                VStack(alignment: .leading, spacing: SidePaneWeb.chartCaptionGap) {
                    Chart {
                        if drawTrend {
                            ForEach(indexed, id: \.element.id) { index, point in
                                LineMark(x: .value("Session", index), y: .value(series.yLabel, point.y))
                                    .foregroundStyle(lineColor)
                                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                                // Shape symbols, not a view per point, so hundreds of sessions lay out quickly:
                                // this session's point a diamond, the others a disc in the card's colour, ringed.
                                if point.current {
                                    PointMark(x: .value("Session", index), y: .value(series.yLabel, point.y))
                                        .symbol(.diamond).symbolSize(CGSize(width: SidePaneWeb.currentPointSide, height: SidePaneWeb.currentPointSide))
                                        .foregroundStyle(Color(hex: "#c99738"))
                                } else {
                                    PointMark(x: .value("Session", index), y: .value(series.yLabel, point.y))
                                        .symbol(.circle).symbolSize(CGSize(width: SidePaneWeb.trendPointSide, height: SidePaneWeb.trendPointSide))
                                        .foregroundStyle(cardFill)
                                    PointMark(x: .value("Session", index), y: .value(series.yLabel, point.y))
                                        .symbol(RingSymbol(lineWidth: SidePaneWeb.trendRimWidth))
                                        .symbolSize(CGSize(width: SidePaneWeb.trendRimSide, height: SidePaneWeb.trendRimSide))
                                        .foregroundStyle(lineColor)
                                }
                            }
                            goalMarks(trendMarks, levels: model.levels)
                        } else {
                            scatterPointMarks(series, color: lineColor, highlight: Palette.textPrimary.color(dark: dark))
                            goalMarks(scatterMarks, levels: model.levels)
                        }
                        selectionMarks(series, drawTrend: drawTrend, color: axisTextColor)
                    }
                    .chartYScale(domain: yTicks.map { $0.first!...$0.last! } ?? natural)
                    .chartXScale(domain: drawTrend ? .automatic : .automatic(includesZero: false))
                    .chartPlotStyle { plot in
                        plot.frame(width: snap.plotSize?.width, height: snap.plotSize?.height)
                        .overlay(alignment: .leading) {
                            if onGrid { Rectangle().fill(axisTextColor.opacity(SidePaneWeb.axisOpacity)).frame(width: SidePaneWeb.hairline) }
                        }
                        .overlay(alignment: .bottom) {
                            if onGrid { Rectangle().fill(axisTextColor.opacity(SidePaneWeb.axisOpacity)).frame(height: SidePaneWeb.hairline).offset(y: SidePaneWeb.hairline) }
                        }
                    }
                    .chartYAxis {
                        if let yTicks {
                            AxisMarks(position: .leading, values: yTicks) { value in
                                AxisValueLabel { axisValueText(value, color: axisTextColor) }
                            }
                        } else {
                            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75)).foregroundStyle(gridColor)
                                AxisValueLabel { axisValueText(value, color: axisTextColor) }
                            }
                        }
                    }
                    .modifier(TrendXAxis(drawTrend: drawTrend, points: series.points, ticks: ticks,
                                         gridColor: gridColor, textColor: axisTextColor, showGrid: !onGrid, formatDate: shortDate,
                                         xTicks: xTicks))
                    .chartScrubbing($selectedPoint, count: series.points.count, alongX: drawTrend, enabled: !expandable) { proxy, index in
                        let point = series.points[index]
                        return drawTrend ? proxy.position(for: (index, point.y)) : proxy.position(for: (point.x, point.y))
                    }
                    .gridSnapped(snap, key: "\(drawTrend ? "trend" : "scatter"):\(series.points.count):\(xTicks?.count ?? 0)",
                                 xSegments: drawTrend ? max(series.points.count - 1, 1) : max((xTicks?.count ?? 1) - 1, 0),
                                 yRange: natural)
                    // Axis titles centred on their axes, the y title turned to run along its axis.
                    .chartXAxisLabel(!drawTrend && !expandable ? series.xLabel : "", position: .bottom, alignment: .center)
                    .chartYAxisLabel(position: .leading, alignment: .center) {
                        // Reading up the axis, as Chart.js turns a y title (Charts turns it the other way).
                        if !expandable { Text(series.yLabel).rotationEffect(.degrees(180)) }
                    }
                    .frame(maxHeight: .infinity)
                    .accessibilityLabel("\(heading), \(series.points.count) sessions")

                    // CompactChartFrame's caption: what's plotted and over how many sessions.
                    if !onGrid, let caption = caption(series, drawTrend: drawTrend) {
                        FGText(caption, size: .xxs, tone: .muted).lineLimit(1)
                    }
                }
                .frame(height: expandable ? SidePaneWeb.compactChartHeight : height)
                .frame(maxHeight: expandable ? nil : .infinity)
            } else if read?.value == nil {
                Text(read?.failure == nil ? "Loading chart…" : "The chart needs a connection the first time.")
                    .font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            } else {
                FGText("Nothing to chart yet.", size: .sm, tone: .muted)
            }
        }
        // .progressChart in ExpandableChartFrame: the whole card expands the chart; its icon in the corner.
        // When expanded onto the page's square grid (ExpandedProgressChart), draw transparently with no card fill or border.
        .padding(.top, onGrid ? 0 : SidePaneWeb.chartPadTop)
        .padding(.horizontal, onGrid ? 0 : Metric.spacing("md"))
        .padding(.bottom, onGrid ? 0 : Metric.spacing("sm"))
        .background(onGrid ? AnyShapeStyle(.clear) : AnyShapeStyle(ThemeColor("color-bg-secondary")), in: RoundedRectangle(cornerRadius: SidePaneWeb.trayRadius))
        .overlay {
            if !onGrid {
                RoundedRectangle(cornerRadius: SidePaneWeb.trayRadius).strokeBorder(Palette.border, lineWidth: SidePaneWeb.hairline)
            }
        }
        .overlay(alignment: .topTrailing) {
            if expandable { FGIcon(WebIcons.expand, size: SidePaneWeb.expandIcon).foregroundStyle(Palette.textMuted).padding(SidePaneWeb.expandInset).allowsHitTesting(false) }
            if onGrid { settingsButton }
        }
        .preference(key: ExpandedChartDetailKey.self,
                    value: onGrid ? ExpandedChartDetail(title: heading, caption: series.flatMap { caption($0, drawTrend: drawTrend) }) : nil)
        .contentShape(Rectangle())
        .onTapGesture {
            if expandable {
                if let onExpand { onExpand(instance) } else { expanded = true }
            }
        }
        .accessibilityElement(children: expandable ? .ignore : .contain)
        .accessibilityLabel(expandable ? "\(heading). Expand chart" : heading)
        .accessibilityAddTraits(expandable ? .isButton : [])
        .accessibilityAction(.default) {
            if expandable {
                if let onExpand { onExpand(instance) } else { expanded = true }
            }
        }
        .task(id: "\(instance["id"]?.string ?? ""):\(instance["comparison_context"].map { "\($0)" } ?? "")") {
            guard let next = model.makeProgressSeries(instance) else { return }
            read = next
            if let activityId = instance["activity_definition_id"]?.string, goals == nil {
                let marked = model.makeGoalConditions(activityId: activityId)
                goals = marked
                Task { await marked.load() }
            }
            await next.load()
        }
        .expandedChart(isPresented: $expanded) {
            ExpandedChartFrame(title: model.definition(for: instance)?["name"]?.string ?? instance["name"]?.string ?? heading,
                               closeLabel: "Back to session", onClose: { expanded = false }) {
                EmptyView()
            } chart: {
                ProgressChartCard(model: model, instance: instance, height: nil, expandable: false, onGrid: true)
            }
        }
    }
}

/// .compareDockBar: a card-coloured, bordered, lifted one-line bar.
private struct CompareDockStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.vertical, SidePaneWeb.dockPadV).padding(.horizontal, SidePaneWeb.dockPadH)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: SidePaneWeb.trayRadius))
            .overlay(RoundedRectangle(cornerRadius: SidePaneWeb.trayRadius)
                .strokeBorder(configuration.isPressed ? ThemeColor("color-border-hover") : Palette.border, lineWidth: SidePaneWeb.hairline))
            .shadow(color: .black.opacity(SidePaneWeb.dockShadowOpacity), radius: SidePaneWeb.dockShadowRadius, y: SidePaneWeb.dockShadowY)
            .contentShape(Rectangle())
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
            VStack(alignment: .leading, spacing: SidePaneWeb.chartGap) {
                if tags.isEmpty {
                    FGText("No tags yet.", size: .sm, tone: .muted)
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
    var showGrid = true
    let formatDate: (Date?) -> String
    /// Round x ticks bounding a scatter's values, when it's snapped to the page grid.
    var xTicks: [Double]? = nil

    func body(content: Content) -> some View {
        if drawTrend {
            content
                .chartXScale(domain: 0...max(1, points.count - 1))
                .chartXAxis {
                    AxisMarks(values: ticks) { value in
                        if showGrid {
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75)).foregroundStyle(gridColor)
                        }
                        AxisValueLabel(anchor: showGrid ? nil : .top, collisionResolution: showGrid ? .automatic : .disabled) {
                            if let index = value.as(Int.self), points.indices.contains(index) {
                                Text(formatDate(points[index].date))
                                    .font(Metric.font(size: 10))
                                    .foregroundStyle(textColor)
                            }
                        }
                    }
                }
        } else if let xTicks, let first = xTicks.first, let last = xTicks.last {
            content
                .chartXScale(domain: first...last)
                .chartXAxis {
                    AxisMarks(values: xTicks) { value in
                        // Centred under its tick, as Chart.js draws them.
                        // Every round tick is labelled, the ends included.
                        AxisValueLabel(anchor: .top, collisionResolution: .disabled) { axisValueText(value, color: textColor) }
                    }
                }
        } else {
            content
                .chartXScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks { value in
                        if showGrid {
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75)).foregroundStyle(gridColor)
                        }
                        AxisValueLabel { axisValueText(value, color: textColor) }
                    }
                }
        }
    }
}

/// A point's rim, as a shape Swift Charts draws itself (a hollow circle `lineWidth` thick, inside its bounds).
struct RingSymbol: ChartSymbolShape {
    let lineWidth: CGFloat
    var perceptualUnitRect: CGRect { CGRect(x: 0, y: 0, width: 1, height: 1) }

    func path(in rect: CGRect) -> Path {
        Path(ellipseIn: rect.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)).strokedPath(StrokeStyle(lineWidth: lineWidth))
    }
}

/// A numeric axis value as the Progress charts label it.
private func axisValueText(_ value: AxisValue, color: Color) -> some View {
    Text(value.as(Double.self).map(ProgressAggregations.format) ?? "")
        .font(Metric.font(size: 10))
        .foregroundStyle(color)
}

/// Sizes the side pane takes from the web's stylesheets.
enum SidePaneWeb {
    static let trendPointSide: CGFloat = 5.5 // web: client/src/components/analytics/visualizations/activities/MetricTrends.jsx pointRadius
    static let trendRimSide: CGFloat = 7 // web: client/src/components/analytics/visualizations/activities/MetricTrends.jsx pointRadius
    static let trendRimWidth: CGFloat = 1.5 // web: client/src/components/analytics/visualizations/activities/MetricTrends.jsx borderWidth
    static let currentPointSide: CGFloat = 12.7 // web: client/src/components/analytics/visualizations/activities/MetricTrends.jsx highlighted point
    static let scatterPointSide: CGFloat = 6 // web: client/src/components/analytics/ScatterPlot.jsx pointRadius
    static let scatterCurrentSide: CGFloat = 10 // web: client/src/components/analytics/ScatterPlot.jsx pointRadius (+2 highlighted)
    static let scatterRim: CGFloat = 1 // web: client/src/components/analytics/ScatterPlot.jsx pointBorderWidth
    static let scatterCurrentRim: CGFloat = 2 // web: client/src/components/analytics/ScatterPlot.jsx pointBorderWidth (highlighted)
    static let hairline: CGFloat = 1 // web: client/src/components/sessionDetail/SessionSidePane.module.css .divider
    static let trayRadius: CGFloat = 6 // web: client/src/components/sessionDetail/SessionSidePane.module.css .detailsPanelToggle
    static let toggleButtonHeight: CGFloat = 28 // web: client/src/components/sessionDetail/SessionSidePane.module.css .detailsPanelButton
    static let toggleButtonPadH: CGFloat = 10 // web: client/src/components/sessionDetail/SessionSidePane.module.css .detailsPanelButton
    static let emptyPadding: CGFloat = 20 // web: client/src/components/sessionDetail/ProgressPanel.module.css .timelineEmpty
    static let sectionBottom: CGFloat = 18 // web: client/src/components/sessionDetail/ProgressPanel.module.css .timelineSection
    static let noteGap: CGFloat = 6 // web: client/src/components/notes/NoteTimeline.module.css .timeline
    static let selectorGap: CGFloat = 6 // web: client/src/components/sessionDetail/ProgressPanel.module.css .timelineSelector
    static let modeHeight: CGFloat = 30 // web: client/src/components/sessionDetail/ProgressPanel.module.css .compareMode
    static let modePadH: CGFloat = 6 // web: client/src/components/sessionDetail/ProgressPanel.module.css .compareMode
    static let chartPadTop: CGFloat = 10 // web: client/src/components/sessionDetail/ProgressPanel.module.css .progressChart
    static let chartHeaderClearance: CGFloat = 20 // web: client/src/components/sessionDetail/ProgressPanel.module.css .progressChartHeader
    static let expandIcon: CGFloat = 14 // web: client/src/components/common/ExpandableChartFrame.jsx ExpandIcon size
    static let expandInset: CGFloat = 6 // web: client/src/components/common/ExpandableChartFrame.module.css .icon
    static let pointAlpha: Double = 0.7 // web: client/src/components/analytics/ScatterPlot.jsx backgroundColor b3
    static let notesTopPad: CGFloat = 22 // web: client/src/components/sessionDetail/ProgressPanel.module.css .timelineSection
    static let hierarchySectionTopPad: CGFloat = 22 // web: client/src/components/sessionDetail/SessionGoalHierarchyPanel.module.css .panel
    static let hierarchyTopPad: CGFloat = 5 // web: client/src/components/sessionDetail/SessionGoalHierarchyPanel.module.css .goalList
    static let selectExtraPadV: CGFloat = 3.5 // web: client/src/components/sessionDetail/ProgressPanel.module.css .timelineSelector
    static let checkRowMinHeight: CGFloat = 20 // web: client/src/components/sessionDetail/ProgressPanel.module.css .scopeToggle
    static let chevronSize: CGFloat = 10 // web: client/src/components/sessionDetail/ProgressCompareControls.jsx ChevronIcon size
    static let dividerMix: Double = 70 // web: client/src/components/sessionDetail/ProgressPanel.module.css .compareDivider
    static let dockPadV: CGFloat = 6 // web: client/src/components/sessionDetail/ProgressPanel.module.css .compareDockBar
    static let dockPadH: CGFloat = 10 // web: client/src/components/sessionDetail/ProgressPanel.module.css .compareDockBar
    static let dockShadowOpacity: Double = 0.25 // web: client/src/components/sessionDetail/ProgressPanel.module.css .compareDockBar
    static let dockShadowRadius: CGFloat = 6 // web: client/src/components/sessionDetail/ProgressPanel.module.css .compareDockBar
    static let dockShadowY: CGFloat = 4 // web: client/src/components/sessionDetail/ProgressPanel.module.css .compareDockBar
    static let dockInOffset: CGFloat = 4 // web: client/src/components/sessionDetail/ProgressPanel.module.css compareDockIn
    static let dockInDuration: Double = 0.15 // web: client/src/components/sessionDetail/ProgressPanel.module.css .compareDockBar
    static let compactChartHeight: CGFloat = 171.5 // web: client/src/components/sessionDetail/ProgressPanel.module.css .chartFade
    static let chartGap: CGFloat = 6 // web: client/src/components/sessionDetail/ProgressPanel.module.css .progressChart
    static let chartCaptionGap: CGFloat = 2 // web: client/src/components/sessionDetail/ProgressPanel.module.css .chartFade
    static let goalLineWidth: CGFloat = 1.5 // web: client/src/components/goalDetail/ConditionProgressChart.jsx borderWidth
    static let goalDotSize: CGFloat = 5 // web: client/src/components/goalDetail/ConditionProgressChart.jsx pointRadius
    static let currentDotSize: CGFloat = 11 // web: client/src/components/goalDetail/ConditionProgressChart.jsx highlight pointRadius
    static let legendDotSize: CGFloat = 6 // web: client/src/components/goalDetail/ConditionProgressChart.jsx legend swatch
    static let axisOpacity: Double = 0.55 // web: client/src/components/analytics/chartDensityOptions.js expanded axis border
}
