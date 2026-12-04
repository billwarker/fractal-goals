import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// pages/SessionDetail.jsx at phone width: the session's sections and their activities, and the dock
/// that opens the side pane (Details | Progress) as a sheet.
struct SessionDetailView: View {
    @State var model: SessionDetailModel
    @Environment(AppModel.self) private var app
    @Binding var path: [Route]
    @State private var failure: String?
    @State private var conflict: (instanceId: String, running: JSONValue, target: Double?)?

    var body: some View {
        GeometryReader { screen in
            // --mobile-sidebar-height: min(82dvh, 760px, the viewport less the navigation).
            let full = screen.size.height
            VStack(spacing: 0) {
                ZStack {
                    VStack(spacing: 0) {
                        AppHeader(model: HeaderModel(app: app, rootId: model.rootId), current: nil, path: $path)
                        ScrollView {
                            VStack(spacing: Metric.spacing("lg")) {
                                SyncIndicator(model: SyncStatusModel(app: app, scope: model.sessionId))
                                if model.session == nil {
                                    if model.loaded {
                                        FGText("This session isn't on this phone yet.", size: .sm, tone: .muted)
                                            .padding(.top, 40)
                                    } else {
                                        ProgressView().padding(.top, 40)
                                    }
                                }
                                if model.isQuick {
                                    QuickSessionWorkspace(model: model, run: run)
                                } else {
                                    ForEach(model.sections) { section in
                                        SessionSectionView(model: model, section: section, run: run, startTimer: startTimer)
                                    }
                                }
                            }
                            .padding(.horizontal, Metric.spacing("md"))
                            .padding(.vertical, Metric.spacing("md"))
                        }
                        // .content-container's ruled page, still behind the scrolling session (16pt on a phone).
                        .gridPaper(spacing: Metric.spacing("lg"))
                    }
                    // The side pane opens over the page and under the dock, as the mobile sidebar does.
                    BottomSheet(isPresented: Binding(get: { model.pane != nil }, set: { if !$0 { model.pane = nil } }),
                                height: min(full * 0.82, 760, full - 56)) {
                        if let pane = model.pane {
                            SessionSidePane(model: model, pane: pane, run: run, path: $path, close: { model.pane = nil })
                        }
                    }
                }
                // A quick session has no side pane.
                if !model.isQuick { dock }
            }
        }
        .background(Palette.appBackground)
        .task { await model.observe() }
        // Speed tests: the page's content is on screen (Perf.mark("page") in UITestControl).
        .onChange(of: model.loaded, initial: true) { _, ready in
            if ready {
                DispatchQueue.main.async { Perf.finish("page") }
                DispatchQueue.main.async { Perf.finish("create-session") }
            }
        }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .confirmationDialog(conflictTitle, isPresented: Binding(get: { conflict != nil }, set: { if !$0 { conflict = nil } }),
                            titleVisibility: .visible) {
            if let conflict {
                Button("Complete it and start this one") {
                    run { try await model.start(conflict.instanceId, target: conflict.target, switching: true) }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private var conflictTitle: String {
        let name = conflict?.running["name"]?.string ?? conflict?.running["definition_name"]?.string ?? "Another activity"
        return "\(name) is still running"
    }

    /// Runs a change, showing why it couldn't be made.
    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            do { try await action() } catch { failure = error.localizedDescription }
        }
    }

    /// startTimerWithConflict: another running item asks whether to switch.
    private func startTimer(_ instanceId: String, _ target: Double?) {
        Task {
            do {
                try await model.start(instanceId, target: target)
            } catch let error as SessionDetailModel.Failure {
                if let running = error.running { conflict = (instanceId, running, target) } else { failure = error.message }
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    /// SessionDetailMobileDock: Details and Progress, the open one filled.
    private var dock: some View {
        HStack(spacing: Metric.spacing("sm")) {
            ForEach(SessionDetailModel.Pane.allCases, id: \.self) { pane in
                let on = model.pane == pane || (model.pane == nil && pane == .details)
                Button { withAnimation(.easeOut(duration: 0.25)) { model.pane = model.pane == pane ? nil : pane } } label: {
                    Text(pane.rawValue).font(Metric.font("md", weight: .semibold))
                        .foregroundStyle(on ? ThemeColor("color-text-inverse") : Palette.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(on ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(Palette.card), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(on ? Palette.brand : Palette.border, lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 12, trailing: 12))
        .background(ThemeColor("color-bg-sidebar"))
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }
}

/// SessionSection: the section's name, its time so far and average, then its items.
struct SessionSectionView: View {
    let model: SessionDetailModel
    let section: SessionDetailModel.Section
    let run: (@escaping () async throws -> Void) -> Void
    let startTimer: (String, Double?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            HStack(alignment: .firstTextBaseline, spacing: Metric.spacing("md")) {
                // .sectionTitle: xl, 600.
                Text(section.name)
                    .font(Metric.font("xl", weight: .semibold))
                    .lineHeight(18, 27.9)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                // .sectionDurationField: the label, then .sectionDuration (sm, mono) 10 after it.
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("Duration")
                        .font(Metric.font("2xs"))
                        .foregroundStyle(Palette.textMuted)
                    Text(SessionTime.clock(model.recordedDuration(section)))
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(Palette.success)
                    if let average = model.average(section) {
                        Text("Avg \(average)")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(Palette.textMuted)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Metric.spacing("sm"))
            VStack(spacing: Metric.spacing("lg")) {
                let positions = model.positions
                ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                    switch item {
                    case .activity(let instance):
                        SessionActivityCard(model: model, instance: instance, sectionIndex: section.index, itemIndex: index,
                                            itemCount: section.items.count, position: positions[item.id], run: run, startTimer: startTimer)
                    case .circuit(let circuit):
                        CircuitRunCard(model: model, run: circuit, sectionIndex: section.index, itemIndex: index,
                                       itemCount: section.items.count, position: positions[item.id], run_: run)
                    }
                }
                if !model.completed {
                    SessionAddActivityButton(model: model, sectionIndex: section.index, run: run)
                        .padding(.horizontal, Metric.spacing("sm"))
                }
            }
        }
        .padding(.vertical, Metric.spacing("lg"))
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("lg")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("lg")).strokeBorder(ThemeColor("color-border-card"), lineWidth: 1))
    }
}

/// SessionAddActivityButton and the section's activity selector: pick an activity or circuit, or create
/// one natively with ActivityBuilderSheet / CircuitBuilderSheet.
struct SessionAddActivityButton: View {
    let model: SessionDetailModel
    let sectionIndex: Int
    let run: (@escaping () async throws -> Void) -> Void
    @Environment(AppModel.self) private var app
    @State private var picking = false
    @State private var chosen: Set<String> = []
    @State private var circuits: CachedRead?
    @State private var creatingActivity = false
    @State private var creatingCircuit = false

    var body: some View {
        Button { picking = true } label: {
            FGText("+ Add Activity", size: .sm, tone: .secondary, weight: .medium)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Palette.input, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fgModal(isPresented: $picking) {
            WebModal(title: "Add Activity") {
                VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                    if let scope = model.goalScope { GoalScopeIndicator(model: model, scope: scope) }
                    let scope = model.goalScope
                    // ActivitySelectorPanel: the shared selector; a scoped goal narrows it to that goal's activities.
                    let offered = model.definitions.values.filter { definition in
                        guard let scope, let id = definition["id"]?.string else { return true }
                        return scope.activityIds.contains(id)
                    }
                    FGActivitySelector(activities: Array(offered), groups: model.groups,
                                       circuits: (circuits?.value?.array ?? circuits?.value?["items"]?.array ?? [])
                                           .filter { $0["archived_at"].present == nil },
                                       selectedActivityIds: $chosen, allowGroupSelection: false, showTypeToggle: true,
                                       onSelectCircuit: { definition in
                                           picking = false
                                           run { try await model.addCircuit(section: sectionIndex, definition: definition) }
                                       },
                                       onCreateActivity: { creatingActivity = true },
                                       onCreateCircuit: { creatingCircuit = true })
                }
            }
            .onChange(of: chosen) { _, ids in
                guard let id = ids.first, let definition = model.definitions[id] else { return }
                chosen = []
                picking = false
                let scope = model.goalScope
                run {
                    let instanceId = try await model.addActivity(section: sectionIndex, definition: definition)
                    // shouldAutoLinkToScopedGoal: an activity only one-off links offer joins the scoped goal too.
                    if let scope, scope.instanceLinkedIds.contains(id), let goalId = scope.goal["id"]?.string,
                       let instance = model.instance(instanceId) {
                        try await model.setGoalLink(instance, goalId: goalId, linked: true)
                    }
                }
            }
            .task {
                let read = model.makeCircuitDefinitions()
                circuits = read
                await read.load()
            }
            .fgModal(isPresented: $creatingActivity) {
                let actModel = ActivitiesModel(app: app, rootId: model.rootId)
                ActivityBuilderSheet(model: actModel, editing: nil, seed: nil, copy: false)
                    .task { await actModel.observe() }
            }
            .fgModal(isPresented: $creatingCircuit) {
                let actModel = ActivitiesModel(app: app, rootId: model.rootId)
                CircuitBuilderSheet(model: actModel, circuit: nil, copy: false, onCreated: {
                    Task { await circuits?.load() }
                })
                .task { await actModel.observe() }
            }
        }
    }
}

/// ActivitySelectorPanel's GoalScopeIndicator: the goal activities are scoped to, with Clear scope (and Retry when
/// its activities couldn't be read).
struct GoalScopeIndicator: View {
    let model: SessionDetailModel
    let scope: SessionDetailModel.GoalScope
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let goal = scope.goal
        let dark = scheme == .dark
        HStack(spacing: Metric.spacing("sm")) {
            GoalIcon(shape: model.levels.icon(for: goal), color: Color(hex: model.levels.color(for: goal, dark: dark)),
                     secondaryColor: Color(hex: model.levels.secondaryColor(for: goal, dark: dark)), isSmart: false,
                     size: GoalScopeIndicator.iconSize)
                .frame(width: GoalScopeIndicator.iconSize, height: GoalScopeIndicator.iconSize)
            FGText(goal["name"]?.string ?? "", weight: .bold)
            Spacer(minLength: 0)
            if scope.failed {
                Button("Retry") { Task { await model.toggleGoalScope(goal); await model.toggleGoalScope(goal) } }
                    .buttonStyle(.fg(.secondary, size: .sm))
            }
            Button("Clear scope") { model.clearGoalScope() }.buttonStyle(.fg(.link, size: .sm))
        }
        .accessibilityElement(children: .contain)
    }

    static let iconSize: CGFloat = 16 // web: client/src/components/common/ActivitySelectorPanel.jsx GoalIcon size
}

