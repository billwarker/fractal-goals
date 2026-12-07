import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// pages/SessionDetail.jsx at phone width: the session's sections and their activities, and the dock
/// that opens the side pane (Details | Progress) as a sheet.
struct SessionDetailView: View {
    enum Web {
        static let backdropOpacity: Double = 0.6 // web: client/src/components/atoms/ModalBackdrop.module.css .backdrop
        static let pickerBottomExtra: CGFloat = 24 // web: client/src/components/sessionDetail/SessionSection.module.css .mobileSelectorSheet
        static let closeIconSize: CGFloat = 16 // web: client/src/components/common/ActivitySelectorPanel.module.css .closeBtn
        static let closeHitSize: CGFloat = 44 // web: client/src/components/common/ActivitySelectorPanel.module.css .closeBtn
        static let expandedMinHeight: CGFloat = 280 // web: client/src/components/sessionDetail/ProgressPanel.module.css .progressChart
        static let expandedChromeInset: CGFloat = 260 // web: client/src/components/sessionDetail/ProgressPanel.module.css .progressChart
        static let expandedCloseSide: CGFloat = 32 // web: client/src/pages/SessionDetail.module.css .mobilePaneClose
    }
    static let pickerBottomExtra = Web.pickerBottomExtra
    static let closeIconSize = Web.closeIconSize
    static let closeHitSize = Web.closeHitSize

    @State var model: SessionDetailModel
    @Environment(AppModel.self) private var app
    @Binding var path: [Route]
    @State private var failure: String?
    @State private var conflict: (instanceId: String, running: JSONValue, target: Double?)?
    @State private var pickingSection: Int?
    @State private var expandedChartInstance: JSONValue?

    var body: some View {
        GeometryReader { screen in
            // --mobile-sidebar-height: min(82dvh, 760px, the viewport less the navigation).
            let full = screen.size.height
            ZStack {
                VStack(spacing: 0) {
                    ZStack {
                        VStack(spacing: 0) {
                            AppHeader(model: app.header(rootId: model.rootId), current: nil, path: $path)
                            ZStack {
                                ScrollView {
                                    VStack(spacing: Metric.spacing("lg")) {
                                        SyncIndicator(model: SyncStatusModel(app: app, scope: model.sessionId))
                                        // SessionDetail.jsx's StatusState while loading, and when there's no such session.
                                        if model.session == nil {
                                            if model.loaded {
                                                FGEmptyState(title: "Session Not Found",
                                                             description: "The requested session does not exist or is no longer available.",
                                                             actionLabel: "Return to Sessions") {
                                                    swapPage { path = [.sessions(rootId: model.rootId)] }
                                                }
                                            } else {
                                                FGEmptyState(title: "Loading Session",
                                                             description: "Fetching your sections, activities, notes, and goals.")
                                            }
                                        }
                                        if model.isQuick {
                                            QuickSessionWorkspace(model: model, run: run)
                                        } else {
                                            ForEach(model.sections) { section in
                                                SessionSectionView(model: model, section: section, run: run, startTimer: startTimer,
                                                                   addActivity: { pickingSection = section.index })
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.horizontal, Metric.spacing("md"))
                                    .padding(.vertical, Metric.spacing("md"))
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                // Scrolling the session puts a field's keyboard away.
                                .scrollDismissesKeyboard(.interactively)
                                .opacity(expandedChartInstance == nil ? 1 : 0)
                                .allowsHitTesting(expandedChartInstance == nil)

                                // useExpandedProgressChart: expanded chart replaces the session content in place
                                // while the session ScrollView stays mounted underneath so scroll state survives.
                                if let chartInstance = expandedChartInstance {
                                    VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                                        HStack {
                                            FGText(model.definition(for: chartInstance)?["name"]?.string ?? chartInstance["name"]?.string ?? "Progress Chart",
                                                   size: .md, weight: .bold)
                                            Spacer(minLength: 0)
                                            Button {
                                                withAnimation(.easeOut(duration: 0.2)) {
                                                    expandedChartInstance = nil
                                                    model.pane = .progress
                                                }
                                            } label: {
                                                FGIcon(WebIcons.close, size: Web.closeIconSize).foregroundStyle(Palette.textPrimary)
                                                    .frame(width: Web.expandedCloseSide, height: Web.expandedCloseSide)
                                                    .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                                            }
                                            .buttonStyle(BareButtonStyle())
                                            .accessibilityLabel("Close expanded chart")
                                        }
                                        ProgressChartCard(model: model, instance: chartInstance,
                                                          height: max(Web.expandedMinHeight, full - Web.expandedChromeInset), expandable: false, onGrid: true)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(Metric.spacing("lg"))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                    .transition(.opacity)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .gridPaper(spacing: Metric.spacing("lg"))
                            .clipped()
                        }
                        // The side pane opens over the page and under the dock, as the mobile sidebar does.
                        BottomSheet(isPresented: Binding(get: { model.pane != nil }, set: { if !$0 { model.pane = nil } }),
                                    height: min(full * 0.82, 760, full - 56)) {
                            if let pane = model.pane {
                                SessionSidePane(model: model, pane: pane, run: run, path: $path,
                                                onExpandChart: { instance in
                                                    withAnimation(.easeOut(duration: 0.2)) {
                                                        model.pane = nil
                                                        expandedChartInstance = instance
                                                    }
                                                },
                                                close: { model.pane = nil })
                            }
                        }
                    }
                    // A quick session has no side pane.
                    if !model.isQuick { dock }
                }
                // .mobileSelectorOverlay: full-viewport bottom sheet for "+ Add Activity" (covers the dock and runs under the home indicator, as on the web).
                if let sectionIndex = pickingSection {
                    ZStack(alignment: .bottom) {
                        Color.black.opacity(Web.backdropOpacity).ignoresSafeArea()
                            .onTapGesture { pickingSection = nil }
                        SessionActivityPickerSheet(model: model, sectionIndex: sectionIndex,
                                                   maxHeight: full * 0.82 + screen.safeAreaInsets.bottom,
                                                   safeBottom: screen.safeAreaInsets.bottom, run: run) {
                            pickingSection = nil
                        }
                    }
                    .ignoresSafeArea(edges: .bottom)
                    .zIndex(20)
                }
            }
        }
        .background(Palette.appBackground)
        // Safari's bar over the keyboard: Done leaves the field.
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { dismissKeyboard() }.fontWeight(.semibold)
            }
        }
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
    let addActivity: () -> Void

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
                    Group {
                        switch item {
                        case .activity(let instance):
                            SessionActivityCard(model: model, instance: instance, sectionIndex: section.index, itemIndex: index,
                                                itemCount: section.items.count, position: positions[item.id], run: run, startTimer: startTimer)
                        case .circuit(let circuit):
                            CircuitRunCard(model: model, run: circuit, sectionIndex: section.index, itemIndex: index,
                                           itemCount: section.items.count, position: positions[item.id], run_: run)
                        }
                    }
                    // SessionActivityDragCard: drag-to-reorder alongside the up/down rail.
                    .draggable(item.id)
                    .dropDestination(for: String.self) { dropped, _ in
                        guard let draggedId = dropped.first,
                              let fromIndex = section.items.firstIndex(where: { $0.id == draggedId }),
                              fromIndex != index else { return false }
                        run { try await model.moveItem(section: section.index, from: fromIndex, to: index) }
                        return true
                    }
                }
                if !model.completed {
                    SessionAddActivityButton(action: addActivity)
                        .padding(.horizontal, Metric.spacing("sm"))
                }
            }
        }
        .padding(.vertical, Metric.spacing("lg"))
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("lg")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("lg")).strokeBorder(ThemeColor("color-border-card"), lineWidth: 1))
    }
}

/// SessionAddActivityButton: dashed full-width button that opens the section's activity selector sheet.
struct SessionAddActivityButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FGText("+ Add Activity", size: .sm, tone: .secondary, weight: .medium)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Palette.input, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// SessionSection's .mobileSelectorSheet: bottom sheet hosting ActivitySelectorPanel.
struct SessionActivityPickerSheet: View {
    let model: SessionDetailModel
    let sectionIndex: Int
    let maxHeight: CGFloat
    var safeBottom: CGFloat = 0
    let run: (@escaping () async throws -> Void) -> Void
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @State private var chosen: Set<String> = []
    @State private var circuits: CachedRead?
    @State private var creatingActivity = false
    @State private var copyingActivity: JSONValue?
    @State private var creatingCircuit = false

    private var offeredDefinitions: [JSONValue] {
        let scope = model.goalScope
        return model.definitions.values.filter { definition in
            guard let scope, let id = definition["id"]?.string else { return true }
            return scope.activityIds.contains(id)
        }
    }

    private var activeCircuits: [JSONValue] {
        (circuits?.value?.array ?? circuits?.value?["items"]?.array ?? [])
            .filter { $0["archived_at"].present == nil }
    }

    var body: some View {
        let topShape = UnevenRoundedRectangle(topLeadingRadius: Metric.radius("xl"), topTrailingRadius: Metric.radius("xl"))
        ScrollView {
            VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                if let scope = model.goalScope { GoalScopeIndicator(model: model, scope: scope) }
                // ActivitySelectorPanel: the shared selector; a scoped goal narrows it to that goal's activities.
                FGActivitySelector(activities: offeredDefinitions, groups: model.groups,
                                   circuits: activeCircuits,
                                   selectedActivityIds: $chosen, allowGroupSelection: false, showTypeToggle: true,
                                   onSelectCircuit: { definition in
                                       close()
                                       run { try await model.addCircuit(section: sectionIndex, definition: definition) }
                                   },
                                   onCreateActivity: { creatingActivity = true },
                                   onCreateCircuit: { creatingCircuit = true },
                                   onCopyActivity: { copyingActivity = $0 })
            }
            .padding(.top, Metric.spacing("lg"))
            .padding(.horizontal, Metric.spacing("lg"))
            .padding(.bottom, Metric.spacing("lg") + safeBottom)
        }
        .frame(maxWidth: .infinity, maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .background(ThemeColor("color-bg-surface"), in: topShape)
        .overlay(alignment: .top) { topShape.strokeBorder(Palette.border, lineWidth: 1) }
        .overlay(alignment: .topTrailing) {
            Button(action: close) {
                FGIcon(WebIcons.close, size: SessionDetailView.closeIconSize).foregroundStyle(Palette.textSecondary)
                    .frame(width: SessionDetailView.closeHitSize, height: SessionDetailView.closeHitSize).contentShape(Rectangle())
            }
            .buttonStyle(BareButtonStyle())
            .accessibilityLabel("Close activity picker")
            .padding(.top, Metric.spacing("lg")).padding(.trailing, Metric.spacing("lg"))
        }
        .paritySurface("modal")
        .onChange(of: chosen) { _, ids in
            guard let id = ids.first, let definition = model.definitions[id] else { return }
            chosen = []
            close()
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
        .fgModal(isPresented: Binding(get: { copyingActivity != nil }, set: { if !$0 { copyingActivity = nil } })) {
            if let seed = copyingActivity {
                let actModel = ActivitiesModel(app: app, rootId: model.rootId)
                ActivityBuilderSheet(model: actModel, editing: nil, seed: seed, copy: true)
                    .task { await actModel.observe() }
            }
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

