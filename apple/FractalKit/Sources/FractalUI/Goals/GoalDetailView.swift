import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// components/GoalDetailModal.jsx at phone width: a full panel under the app header, edged in the goal's
/// colour — the header (icon, name, SMART, status, dates) and its tabs, the tab's content, and the
/// footer's Edit, Options and "+ Add …".
struct GoalDetailView: View {
    /// How long the panel takes to open (GoalsView's transition, as FGModalHost's): reads wait for it.
    static let opening: Duration = .milliseconds(200)

    @State var model: GoalDetailModel
    let activeLineage: Set<String>?
    @Binding var path: [Route]
    let close: () -> Void
    /// Opens another goal in the panel (a copy, say).
    var openGoal: (String) -> Void = { _ in }
    /// Opens another goal in create-child mode (after "Create & Add Child").
    var openCreateChild: (String) -> Void = { _ in }
    /// Opens directly into creating a child of this goal (from "+ Add …" on the Goals canvas).
    var startCreating = false
    /// Leaving a form opened that way shows this goal, rather than closing the panel (after "Create & Add Child").
    var createReturnsToGoal = false
    /// Opens directly into editing a past review note (from `/goals?goal=…&review=…`).
    var initialReviewNoteId: String?
    /// Opens directly into a new review (from a program day's "Review").
    var startReviewing = false
    @State private var didStartCreating = false
    @State private var didOpenInitialReview = false
    @State private var editingReviewNoteId: String?
    @State private var screen = GoalDetailScreen.goal
    @Environment(AppModel.self) private var app
    @State private var completionNote = ""
    @State private var sequenceChoice = true
    @State private var sequenceStep: JSONValue?
    @State private var sequencePrimary: (label: String, enabled: Bool, action: () -> Void)?
    @State private var deletePrimary: (label: String, enabled: Bool, action: () -> Void)?
    @State private var busy = false
    @State private var failure: String?
    @State private var formStart = GoalFormValues()
    @State private var formValues = GoalFormValues()
    @State private var formErrors: [String: String] = [:]
    @State private var pickingIcon = false
    @State private var iconDraft: String?
    /// The create form, while one is open.
    @State private var flow: GoalCreateModel?
    @State private var createLeadsToGoal = true
    @State private var askingDiscard = false
    @State private var reviewStatus: String?
    @State private var reviewAnswers: [String: String] = [:]
    /// Set when the review opens, so moving the deadline doesn't take the question away before a retry.
    @State private var reviewNext: GoalMissedDeadlineChoice.Value?
    @State private var activities: GoalActivitiesModel?
    @State private var pickingActivities = false
    @State private var pickedActivities = ActivityPickerSelection()
    @State private var pickerFolded = false
    /// Latched once something on screen shows the goal's notes (GoalDetailModel.observeNotes).
    @State private var notesWanted = false
    @Environment(\.colorScheme) private var scheme

    private var dark: Bool { scheme == .dark }
    private static let closeSize: CGFloat = 24 // web: client/src/components/goals/GoalHeader.module.css .closeButton
    private static let parentIconSize: CGFloat = 14 // web: client/src/components/goals/GoalHeader.jsx .parentGoalIcon
    private static let createButtonPad: CGFloat = 4 // web: client/src/components/GoalDetailModal.module.css .completionFooterActionRow[data-compact-row] (phones)
    private static let footerButtonHeight: CGFloat = 44 // web: client/src/components/GoalDetailModal.module.css .completionFooterButton
    private static let waitingOpacity: Double = 0.45 // web: client/src/components/GoalDetailModal.module.css .createFooterSubmitButton:disabled
    private static let iconHitSize: CGFloat = 44 // web: client/src/components/goals/GoalHeader.module.css .titleIconButton
    private static let iconActiveBgOpacity: Double = 0.16 // web: client/src/components/goals/GoalHeader.module.css .titleIconButtonActive
    private static let iconIdleBorderOpacity: Double = 0.45 // web: client/src/components/goals/GoalHeader.module.css .titleIconButton

    var body: some View {
        // Creating a child, the header shows the new goal's level.
        let goal: JSONValue = screen == .create ? ["type": .string(flow?.type ?? "")] : model.goal ?? [:]
        let levels = model.levels
        let color = model.completed && screen != .create ? levels.completedColor(dark: dark) : levels.color(for: goal, dark: dark)
        VStack(spacing: 0) {
            // .modalContent's top border in the goal's colour.
            Rectangle().fill(Color(hex: color)).frame(height: 4)
            Group {
                header(goal: goal, color: color)
                ScrollView {
                    Group {
                        switch screen {
                        case .complete, .uncomplete:
                            GoalCompletionScreen(model: model, completing: screen == .complete, color: color, note: $completionNote,
                                                 sequenceChoice: $sequenceChoice, sequenceStep: sequenceStep)
                        case .options:
                            GoalOptionsScreen(model: model, color: color, go: { screen = $0 }, run: run,
                                              openCopy: { id in screen = .goal; openGoal(id) })
                        case .move: GoalMoveScreen(model: model, back: { screen = .goal }, run: run)
                        case .convert: GoalConvertScreen(model: model, back: { screen = .goal }, run: run)
                        case .delete: GoalDeleteScreen(model: model, run: run, closePanel: close, primary: $deletePrimary)
                        case .sequence:
                            GoalSequenceScreen(model: model, back: { screen = .goal }, run: run, primary: $sequencePrimary)
                        case .review:
                            GoalReviewScreen(model: model, status: $reviewStatus, answers: $reviewAnswers, next: $reviewNext)
                        case .edit:
                            if pickingIcon {
                                GoalIconPickerScreen(
                                    selectedIcon: $iconDraft,
                                    levelDefaultIcon: levelDefaultIcon(for: goal),
                                    accentColor: color,
                                    secondaryColor: model.completed ? levels.completedSecondaryColor(dark: dark)
                                        : levels.secondaryColor(for: goal, dark: dark),
                                    isSmart: model.isSmart,
                                    animated: app.animatedIcons,
                                    isRootGoal: GoalDetailModel.field(goal, "parent_id")?.string == nil
                                )
                            } else {
                                GoalFormView(model: model, creating: nil, values: $formValues, errors: $formErrors)
                            }
                        case .create:
                            if let flow {
                                if pickingIcon {
                                    GoalIconPickerScreen(
                                        selectedIcon: $iconDraft,
                                        levelDefaultIcon: levelDefaultIcon(for: goal),
                                        accentColor: color,
                                        secondaryColor: levels.secondaryColor(for: goal, dark: dark),
                                        isSmart: flow.smart.allSatisfy { $0 },
                                        animated: app.animatedIcons,
                                        isRootGoal: false
                                    )
                                } else {
                                    GoalCreateFlowView(flow: flow, accentColor: color, selection: $pickedActivities, run: run)
                                }
                            }
                        case .goal: content(color: color)
                        }
                    }
                    .padding(.top, Metric.spacing("sm"))
                    .padding(.horizontal, Metric.spacing("lg"))
                    .padding(.bottom, Metric.spacing("xl"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // Each step of the create form starts at its top.
                .id(screen == .create ? flow?.step.rawValue : nil)
                .background(Palette.appBackground)
                // The footer steps aside while the keyboard is up (the field being typed in has the room), except
                // the Notes tab's composer, which is that field.
                if !KeyboardAssist.shared.visible || (screen == .goal && model.tab == .notes) {
                    // Deleting closes the panel, so its toast doesn't wait above a footer on its way out.
                    footerFor(color: color).raisesToast(screen != .delete)
                }
            }
        }
        .background(ThemeColor("color-bg-surface"))
        .alert("Discard this goal?", isPresented: $askingDiscard) {
            Button("Keep editing", role: .cancel) {}
            Button("Discard", role: .destructive) { closeCreate() }
        } message: {
            Text(flow?.discardMessage ?? "")
        }
        .disabled(busy || flow?.isCreating == true)
        .onChange(of: screen) { _, next in
            if next != .edit && next != .create { pickingIcon = false }
        }
        // Read once the panel is in place, so its opening isn't interrupted by the reads landing.
        .task {
            try? await Task.sleep(for: GoalDetailView.opening)
            await model.observe()
        }
        .onChange(of: model.loaded, initial: true) { _, loaded in
            if loaded { DispatchQueue.main.async { Perf.finish("goal-detail") } }
        }
        .task(id: notesWanted) {
            guard notesWanted else { return }
            await model.observeNotes()
        }
        .onChange(of: model.tab == .notes || model.completed || initialReviewNoteId != nil, initial: true) { _, wanted in
            if wanted { notesWanted = true }
        }
        .onChange(of: model.tab, initial: true) { _, tab in
            if tab == .activities && activities == nil { activities = model.makeActivities() }
        }
        .onChange(of: screen) { _, next in
            sequenceStep = nil
            sequenceChoice = true
            if next == .complete || next == .uncomplete {
                Task {
                    let sequence = await model.loadSequence()
                    sequenceStep = next == .complete ? sequence?["next_step"] : sequence?["next_step_begun_by_this"]
                    if sequenceStep?.isNull == true { sequenceStep = nil }
                }
            }
        }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .onChange(of: model.goal != nil, initial: true) { _, loaded in
            handleInitialCreate(loaded)
            if loaded, startReviewing, !didOpenInitialReview {
                didOpenInitialReview = true
                startReview()
            }
        }
        .onChange(of: model.notes.total, initial: true) { _, _ in handleInitialReview() }
    }

    private func handleInitialCreate(_ loaded: Bool) {
        guard startCreating, !didStartCreating, loaded else { return }
        didStartCreating = true
        createLeadsToGoal = createReturnsToGoal
        if let first = model.childTypes.first {
            startCreate(first)
        }
    }

    private func handleInitialReview() {
        guard !didOpenInitialReview, let targetId = initialReviewNoteId,
              let note = model.notes.note(id: targetId) else { return }
        didOpenInitialReview = true
        startEditReview(note)
    }

    private func reviewFooter(color: String) -> some View {
        let answered = reviewStatus != nil || reviewAnswers.values.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let ready = answered && reviewNext?.needsDate(today: model.reviewToday) != true
        return footerRow {
            footerButton("Cancel", color: color, filled: false) {
                editingReviewNoteId = nil
                screen = .goal
            }
            footerButton(editingReviewNoteId == nil ? "Save review" : "Update review", color: color, filled: true) {
                let status = reviewStatus, answers = reviewAnswers, editId = editingReviewNoteId, next = reviewNext
                run {
                    if let editId {
                        try await model.updateReview(noteId: editId, status: status, answers: answers)
                    } else {
                        try await model.writeReview(status: status, answers: answers,
                                                    deadline: next?.choice == .move ? next?.deadline : nil)
                        Haptics.add()
                    }
                    editingReviewNoteId = nil
                    screen = .goal
                    if next?.choice == .children { startAddChild() }
                }
            }
            .disabled(!ready).opacity(ready ? 1 : 0.55)
        }
    }

    private func startReview() {
        editingReviewNoteId = nil
        reviewStatus = nil
        reviewAnswers = [:]
        reviewNext = model.deadlineMissed ? .init() : nil
        screen = .review
    }

    private func startEditReview(_ note: JSONValue) {
        reviewNext = nil
        editingReviewNoteId = note["id"]?.string
        let data = note["review_data"]
        reviewStatus = data?["status"]?.string
        var loaded: [String: String] = [:]
        if let dict = data?.object {
            for (k, v) in dict where k != "schema" && k != "status" {
                if let s = v.string { loaded[k] = s }
            }
        }
        reviewAnswers = loaded
        screen = .review
    }

    private func startEdit() {
        if let goal = model.goal { formStart = GoalFormValues(goal: goal) }
        formValues = formStart
        formErrors = [:]
        screen = .edit
    }

    private func startAddChild() {
        createLeadsToGoal = true
        if let first = model.childTypes.first { startCreate(first) }
    }

    private func startCreate(_ type: String) {
        flow = GoalCreateModel(parent: model, type: type)
        pickedActivities = .init()
        screen = .create
    }

    /// Cancel and Close: back to where the form was opened from, asking first when there's something to lose.
    private func leaveCreate() {
        if flow?.isDirty == true { askingDiscard = true } else { closeCreate() }
    }

    private func closeCreate() {
        guard createLeadsToGoal else { return close() }
        screen = .goal
        flow = nil
    }

    private func submitCreate() {
        guard let flow else { return }
        Task {
            guard let created = await flow.submit() else { return }
            Haptics.add()
            app.show(Toast(message: created.notice))
            switch created.next {
            case .sibling: startCreate(created.type)
            case .child: openCreateChild(created.id)
            case .done:
                screen = .goal
                self.flow = nil
            }
        }
    }

    /// The form's footer: Edit has Cancel/Save; Create has the 4-step Cancel/Back · Next/Skip · Create row.
    @ViewBuilder
    private func formFooter(color: String) -> some View {
        if screen == .create, let flow {
            createFooter(flow, color: color)
        } else {
            footerRow {
                footerButton("Cancel", color: color, filled: false) { screen = .goal }
                footerButton("Save", color: color, filled: true) {
                    var errors = formValues.conditionErrors(activities: model.activities)
                    if formValues.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { errors["name"] = "Name is required" }
                    formErrors = errors
                    guard errors.isEmpty else { return }
                    let values = formValues
                    let start = formStart
                    run {
                        try await model.save(values, from: start)
                        screen = .goal
                    }
                }
            }
        }
    }

    /// The create form's row: back, then on to the next step or create now, in equal shares. The stepper names the
    /// next step, so the button only says "Next →".
    private func createFooter(_ flow: GoalCreateModel, color: String) -> some View {
        let step = flow.step
        let next: String = switch step {
        case .details: "Next: Activities →"
        case .activities: flow.hasContent(.activities) ? "Next: Completion →" : "Skip →"
        default: flow.hasContent(.completion) ? "Next: Sequence →" : "Skip →"
        }
        let create = flow.isCreating ? "Creating…" : step != .sequence ? "Create"
            : flow.nextAction == .sibling ? "Create & Add Sibling" : flow.nextAction == .child ? "Create & Add Child" : "Create"
        return footerRow { createRow(flow, next: next, create: create, color: color) }
        .opacity(flow.isCreating ? Self.waitingOpacity : 1)
    }

    @ViewBuilder
    private func createRow(_ flow: GoalCreateModel, next: String, create: String, color: String) -> some View {
        let step = flow.step
        createButton(step == .details ? "Cancel" : "← Back", color: color) {
            if let back = GoalCreateModel.Step(rawValue: step.rawValue - 1) { flow.go(to: back) } else { leaveCreate() }
        }
        if let following = GoalCreateModel.Step(rawValue: step.rawValue + 1) {
            createButton(next.hasPrefix("Next") ? "Next →" : next, color: color, filled: true) { flow.go(to: following) }
                .accessibilityLabel(next)
            createButton(create, color: color) { submitCreate() }
        } else {
            createButton(create, color: color, filled: true) { submitCreate() }
        }
    }

    private func createButton(_ title: String, color: String, filled: Bool = false, enabled: Bool = true,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Metric.font("xs", weight: .heavy))
                .foregroundStyle(filled ? AnyShapeStyle(Color(hex: ThemeColors.textColor(on: color))) : AnyShapeStyle(enabled ? Palette.textPrimary : Palette.textSecondary))
                .lineLimit(2).multilineTextAlignment(.center)
                .padding(.horizontal, Self.createButtonPad)
                .frame(maxWidth: .infinity, minHeight: Self.footerButtonHeight)
                .background(filled ? AnyShapeStyle(Color(hex: color)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Color(hex: color), lineWidth: SidePaneWeb.hairline))
                .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        .disabled(!enabled)
    }

    /// Runs an online action, showing its failure.
    private func run(_ action: @escaping () async throws -> Void) {
        busy = true
        Task {
            do { try await action() } catch { failure = OnlineAction.message(error) }
            busy = false
        }
    }

    // MARK: The header (GoalHeader.jsx)

    private func levelDefaultIcon(for goal: JSONValue) -> String {
        var withoutCustom = goal
        if case .object(var dict) = withoutCustom {
            dict.removeValue(forKey: "icon")
            if case .object(var attrs) = dict["attributes"] {
                attrs.removeValue(forKey: "icon")
                dict["attributes"] = .object(attrs)
            }
            withoutCustom = .object(dict)
        }
        return model.levels.icon(for: withoutCustom)
    }

    private func header(goal: JSONValue, color: String) -> some View {
        let levels = model.levels
        let text = Color(hex: ThemeColors.adapt(color, dark: dark, minContrast: ThemeColors.textContrast))
        let canPickIcon = screen == .edit || screen == .create
        let currentDraftIcon: String? = screen == .create ? flow?.values.icon : formValues.icon
        let resolvedIcon = canPickIcon
            ? ((pickingIcon ? iconDraft : currentDraftIcon) ?? levelDefaultIcon(for: goal))
            : levels.icon(for: goal)
        let headerIconView = GoalIcon(
            shape: resolvedIcon, color: Color(hex: color),
            secondaryColor: Color(hex: model.completed && screen != .create ? levels.completedSecondaryColor(dark: dark)
                                   : levels.secondaryColor(for: goal, dark: dark)),
            isSmart: screen == .create ? flow?.smart.allSatisfy { $0 } == true : model.isSmart, size: 28
        )
        .frame(width: 28, height: 28)
        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack(spacing: 10) {
                if canPickIcon {
                    headerIconView
                        .frame(width: Self.iconHitSize, height: Self.iconHitSize)
                        .background(pickingIcon ? Color(hex: color).opacity(Self.iconActiveBgOpacity) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: Metric.radius("md")))
                        .overlay(
                            RoundedRectangle(cornerRadius: Metric.radius("md"))
                                .stroke(Color(hex: color).opacity(pickingIcon ? 1.0 : Self.iconIdleBorderOpacity),
                                        style: StrokeStyle(lineWidth: 1, dash: pickingIcon ? [] : [4, 3]))
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if pickingIcon {
                                pickingIcon = false
                            } else {
                                iconDraft = currentDraftIcon
                                pickingIcon = true
                            }
                        }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel("Choose goal shape")
                } else {
                    headerIconView
                }
                // A name too long for the line pans to its end and back, as on the web (PanningText).
                FGPanningText(screen == .create ? (flow.map { $0.values.name.isEmpty ? nil : $0.values.name } ?? nil) ?? "New Goal" : model.name,
                              font: Metric.font("2xl", weight: .bold))
                    .foregroundStyle(text)
                    .accessibilityAddTraits(.isHeader)
                Button { if screen == .create { leaveCreate() } else { close() } } label: {
                    FGIcon(WebIcons.close, size: 20)
                        .foregroundStyle(Palette.textSecondary)
                        .frame(width: Self.closeSize, height: Self.closeSize)
                        .contentShape(Rectangle().inset(by: -10))
                }
                .buttonStyle(.plain)
                .frame(width: Self.closeSize, height: Self.closeSize)
                .accessibilityLabel("Close")
            }
            if screen == .create, let flow {
                let parentGoal = model.goal ?? [:]
                HStack(spacing: Metric.spacing("sm")) {
                    FGSmartBadge(met: flow.smart, color: color)
                    FGText("+ Create", size: .sm, tone: .success, weight: .bold).fixedSize()
                    HStack(spacing: Metric.spacing("xs")) {
                        FGText("under", size: .xs, tone: .muted)
                        GoalIcon(shape: levels.icon(for: parentGoal), color: Color(hex: levels.color(for: parentGoal, dark: dark)),
                                 secondaryColor: Color(hex: levels.secondaryColor(for: parentGoal, dark: dark)),
                                 isSmart: model.isSmart, size: Self.parentIconSize)
                            .frame(width: Self.parentIconSize, height: Self.parentIconSize)
                        FGText(model.name, size: .xs, weight: .bold)
                            .lineLimit(1).truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                GoalCreateStepper(flow: flow, accentColor: color).padding(.top, Metric.spacing("xs"))
                if flow.step == .activities {
                    GoalActivitiesCounts(model: flow.links, hasParent: true, inherits: flow.values.inheritParentActivities, color: text) { on in
                        flow.values.inheritParentActivities = on
                        run { try await flow.links.setInheritsFromParent(on) }
                    }
                    .padding(.top, 10)
                }
            } else {
                metaRail(color: color, text: text)
                tabs.padding(.top, Metric.spacing("xs"))
                // The Activities tab's counts stay pinned under the tabs, over the goal's colour.
                if screen == .goal && model.tab == .activities, let activities {
                    GoalActivitiesCounts(model: activities, hasParent: GoalDetailModel.field(model.goal, "parent_id")?.string != nil,
                                         inherits: model.inheritsParentActivities, color: text) { on in
                        run { try await activities.setInheritsFromParent(on) }
                    }
                    .padding(.top, 10)
                }
            }
        }
        .padding(.top, Metric.spacing("md"))
        .padding(.horizontal, Metric.spacing("lg"))
        .padding(.bottom, countsActivities ? 14 : 10)
        .background(ThemeColor("color-bg-surface"))
        .overlay(alignment: .bottom) {
            if countsActivities { Rectangle().fill(Color(hex: color)).frame(height: 2) }
        }
    }

    /// The badges and dates, panning sideways on phones.
    private func metaRail(color: String, text: Color) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Metric.spacing("sm")) {
                smartBadge(color: color)
                statusBadge
                HStack(spacing: Metric.spacing("lg")) {
                    ForEach(model.dates, id: \.label) { row in
                        HStack(spacing: 6) {
                            Text(row.label.uppercased()).font(Metric.font(size: 10, weight: .bold)).tracking(0.5).foregroundStyle(text)
                            Text(row.value).font(Metric.font("xs", weight: .medium)).foregroundStyle(Palette.textSecondary)
                        }
                        .fixedSize()
                    }
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Goal status and dates")
    }

    /// SmartBadge: S M A R T, each met letter in the goal's colour, the border too once all are met.
    private func smartBadge(color: String) -> some View {
        FGSmartBadge(met: model.smart.map(\.met), color: color)
    }

    private var statusBadge: some View {
        let status = model.status(activeLineage: activeLineage)
        let (label, border, fill, text): (String, ColorMix, ColorMix, ThemeColor) = switch status {
        case "paused": ("Paused", ColorMix("color-brand-primary", 62, "color-border"), ColorMix("color-brand-primary", 14, "transparent"),
                        Palette.brand)
        case "inactive": ("Inactive", ColorMix("color-border", 100, "transparent"), ColorMix("color-bg-card", 72, "transparent"),
                          Palette.textSecondary)
        default: ("Active", ColorMix("color-brand-success", 62, "color-border"), ColorMix("color-brand-success", 10, "transparent"),
                  Palette.textPrimary)
        }
        return Text(label).font(Metric.font("xs", weight: .bold)).foregroundStyle(text)
            .frame(width: 76, height: 19)
            .background(fill, in: Capsule())
            .overlay(Capsule().strokeBorder(border, lineWidth: 1))
    }

    /// Whether the header holds the activity counts, with the goal's colour under them.
    private var countsActivities: Bool {
        screen == .create ? flow?.step == .activities : screen == .goal && model.tab == .activities
    }

    /// ViewToggleTabs: the four tabs on a track, the chosen one raised.
    private var tabs: some View {
        HStack(spacing: Metric.spacing("xs")) {
            ForEach(GoalDetailModel.Tab.allCases, id: \.self) { tab in
                let active = (screen == .goal || screen == .edit) && model.tab == tab
                Button {
                    screen = .goal
                    model.tab = tab
                } label: {
                    Text(tab.rawValue).font(Metric.font("sm", weight: .semibold))
                        .foregroundStyle(active ? Palette.textPrimary : Palette.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(active ? AnyShapeStyle(Palette.card) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .shadow(color: active ? .black.opacity(0.16) : .clear, radius: 1)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3)
        .background(ThemeColor("color-toggle-track"), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ThemeColor("color-toggle-track-border"), lineWidth: 1))
    }

    // MARK: The tabs

    @ViewBuilder private func content(color: String) -> some View {
        switch model.tab {
        case .notes: notesTab
        case .timeline: GoalTimelineView(model: model.makeTimeline(), goalModel: model, color: color, path: $path)
        case .activities:
            if let activities {
                VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                    if pickingActivities {
                        GoalActivitiesPicker(model: activities, goalModel: model, selection: $pickedActivities, minimized: $pickerFolded, run: run)
                            .padding(.top, Metric.spacing("sm"))
                            .task { await activities.loadParentScope(parentId: GoalDetailModel.field(model.goal, "parent_id")?.string, in: model) }
                    }
                    GoalActivitiesView(model: activities, goalModel: model, color: color, run: run)
                }
            }
        default: details(color: color)
        }
    }

    /// GoalViewMode: the description, programs, analytics and how the goal completes.
    private func details(color: String) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            GoalReviewPrompt(model: model, run: run, review: startReview)
            // The note written when the goal was completed leads its details.
            if let note = model.completionNote {
                VStack(alignment: .leading, spacing: 6) {
                    label("Goal Completion Note")
                    NoteCardView(content: model.notes.card(note), model: model.notes, path: $path, separator: false)
                        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: 6))
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                label("Description")
                let descAttachments = model.goal?["attachments"]?.array ?? model.goal?["attributes"]?["attachments"]?.array ?? []
                let mode = GoalDetailModel.field(model.goal, "completion_condition")?.string
                let threshold = mode == "activity_threshold" ? GoalDetailModel.field(model.goal, "condition") : nil
                let thresholdActivity = threshold?["activity_definition_id"]?.string.flatMap { model.activities[$0] }
                let thresholdText = threshold.map { GoalCondition.describe($0, activity: thresholdActivity) }
                if !model.description.isEmpty {
                    Text(model.description).font(Metric.font("sm")).foregroundStyle(Palette.textPrimary).lineHeight(13, 18.2)
                        .textSelection(.enabled)
                } else if descAttachments.isEmpty && thresholdText == nil {
                    Text("No description").italic().foregroundStyle(Palette.textMuted)
                        .font(Metric.font("sm"))
                }
                MediaAttachmentsView(app: app, rootId: model.rootId, attachments: descAttachments, textForEmbeds: model.description)
                if let thresholdText, !thresholdText.isEmpty {
                    Text(thresholdText)
                        .font(Metric.font("sm"))
                        .foregroundStyle(Palette.textPrimary)
                        .lineHeight(13, 18.2)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: color).opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: color).opacity(0.45), lineWidth: 1))
                }
            }
            if !model.associatedPrograms.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    label("Associated Programs")
                    ForEach(Array(model.associatedPrograms.enumerated()), id: \.offset) { _, program in
                        Button {
                            if let id = program["id"]?.string { path.append(.page("/\(model.rootId)/programs/\(id)")) }
                        } label: {
                            Label(program["name"]?.string ?? "", systemImage: "folder")
                                .font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            GoalChartsCarousel(model: model, run: run, path: $path)
            GoalCompletionSummary(model: model, color: color, completeNow: {
                completionNote = ""
                screen = .complete
            }, openGoal: openGoal)
        }
        .padding(.top, 0)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textPrimary).lineHeight(12, 18.6)
    }

    /// GoalNotesView: which notes to include, then the goal's notes on the timeline.
    private var notesTab: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            FlowLayout(spacing: Metric.spacing("lg"), lineSpacing: 14) {
                toggle("Goal Notes", \.includeGoalNotes)
                toggle("Activity Instance Notes", \.includeActivityNotes)
                toggle("Include Children Data", \.includeDescendants)
            }
            NoteTimelineList(model: model.notes, path: $path, empty: "No notes on this goal yet.")
                .padding(.leading, -16)
        }
    }

    private func toggle(_ title: String, _ key: WritableKeyPath<GoalNoteScope, Bool>) -> some View {
        let on = model.notes.goalScope?[keyPath: key] ?? false
        return Button {
            model.notes.goalScope?[keyPath: key].toggle()
        } label: {
            HStack(spacing: Metric.spacing("sm")) {
                PickerCheck(checked: on).scaleEffect(0.8).frame(width: 16, height: 16)
                Text(title).font(Metric.font("md")).foregroundStyle(on ? Palette.textPrimary : Palette.textSecondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The Notes tab's footer: a note on the goal, sent with Return, with optional media attachments.
    private var composer: some View {
        GoalNoteComposer(app: app, rootId: model.rootId) { content, attachments in
            try await model.notes.addGoalNote(content, attachments: attachments)
            Haptics.add()
        }
        .padding(Metric.spacing("lg"))
        .background(ThemeColor("color-bg-sidebar"))
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    /// What the footer holds on each screen and tab.
    @ViewBuilder private func footerFor(color: String) -> some View {
        switch screen {
        case .goal:
            switch model.tab {
            case .notes: composer
            case .timeline: EmptyView()
            case .activities: activitiesFooter(color: color)
            default: footer(color: color)
            }
        case .complete, .uncomplete: confirmFooter(color: color)
        case .edit, .create:
            if pickingIcon {
                iconPickerFooter(color: color)
            } else {
                formFooter(color: color)
            }
        case .review:
            reviewFooter(color: color)
        default: optionsFooter(color: color)
        }
    }

    // MARK: The footer (GoalDetailModalFooter.jsx)

    private func footer(color: String) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Metric.spacing("sm")) {
                footerButton("Edit", color: color) { startEdit() }
                footerButton("Options", color: color) { screen = .options }
                if model.canAddChild {
                    footerButton("+ Add Child Goal", color: color, action: startAddChild)
                }
                completionButton(color: color)
            }
            .padding(.horizontal, Metric.spacing("lg"))
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 10)
        .background(ThemeColor("color-bg-sidebar"))
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    /// Goal Detail → Edit / Create → Choose goal shape.
    private func iconPickerFooter(color: String) -> some View {
        footerRow {
            createButton("Cancel", color: color) { pickingIcon = false }
            createButton("Use Shape", color: color, filled: true) {
                if screen == .create {
                    flow?.values.icon = iconDraft
                } else {
                    formValues.icon = iconDraft
                }
                pickingIcon = false
            }
        }
    }

    /// Goal Detail → Activities: "+ Associate Activities", then the picker's own buttons while it's open.
    private func activitiesFooter(color: String) -> some View {
        footerRow {
            if pickingActivities, let activities {
                let nothing = pickedActivities.count == 0
                createButton("Cancel", color: color) {
                    pickedActivities = .init()
                    pickingActivities = false
                }
                createButton("Clear", color: color, enabled: !nothing) { pickedActivities = .init() }
                createButton("Add Selected (\(pickedActivities.count))", color: color, filled: !nothing, enabled: !nothing) {
                    GoalActivitiesPicker.add($pickedActivities, to: activities, run: run) { pickingActivities = false }
                }
            } else {
                footerButton("+ Associate Activities", color: color, filled: false) {
                    pickedActivities = .init()
                    pickerFolded = false
                    pickingActivities = true
                }
            }
        }
    }

    /// The completion button: the goal's colour while open; a gradient in the completed colours once done.
    private func completionButton(color: String) -> some View {
        let levels = model.levels
        let completedColor = levels.completedColor(dark: dark)
        let secondary = levels.completedSecondaryColor(dark: dark)
        return Button {
            guard !model.paused else { return }
            completionNote = ""
            screen = model.completed ? .uncomplete : .complete
        } label: {
            Text(model.completionLabel).font(Metric.font("sm", weight: .heavy))
                .foregroundStyle(model.completed ? AnyShapeStyle(Color(hex: ThemeColors.textColor(on: completedColor)))
                                 : AnyShapeStyle(Palette.textPrimary))
                .lineLimit(1)
                .padding(.horizontal, 15)
                .frame(minWidth: 134, minHeight: Self.footerButtonHeight)
                .background {
                    if model.completed {
                        LinearGradient(colors: [Color(hex: completedColor), Color(hex: secondary)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Color(hex: model.completed ? completedColor : color), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.paused)
    }

    /// The completion views' footer: Cancel, then Complete Goal or Mark Incomplete.
    private func confirmFooter(color: String) -> some View {
        footerRow {
            footerButton("Cancel", color: color, filled: false) { screen = .goal }
            footerButton(screen == .complete ? "Complete Goal" : "Mark Incomplete", color: color, filled: true) {
                let completing = screen == .complete
                let choice = sequenceStep == nil ? nil : sequenceChoice
                run {
                    if completing {
                        try await model.complete(note: completionNote, beginNext: choice)
                        Haptics.add()
                    } else {
                        try await model.uncomplete(pauseNext: choice)
                        Haptics.action()
                    }
                    screen = .goal
                }
            }
        }
    }

    /// Options' footer: Cancel, and a sub-view's own action (Save sequence…, Delete Goal).
    private func optionsFooter(color: String) -> some View {
        footerRow {
            footerButton("Cancel", color: color, filled: false) { screen = .goal }
            if screen == .sequence, let primary = sequencePrimary {
                // An outline that can still be read until it can be pressed.
                footerButton(primary.label, color: color, filled: primary.enabled, ink: primary.enabled ? nil : Palette.textSecondary, action: primary.action)
                    .disabled(!primary.enabled)
            } else if screen == .delete, let primary = deletePrimary {
                // .footerDangerButton: filled once it can be pressed, an outline that can still be read until then.
                Button(action: primary.action) {
                    Text(primary.label).font(Metric.font("sm", weight: .heavy))
                        .foregroundStyle(primary.enabled ? AnyShapeStyle(ThemeColor("color-text-inverse")) : AnyShapeStyle(Palette.textSecondary))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: Self.footerButtonHeight)
                        .background(primary.enabled ? AnyShapeStyle(Palette.danger) : AnyShapeStyle(.clear),
                                    in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
                            .strokeBorder(primary.enabled ? AnyShapeStyle(Palette.danger) : AnyShapeStyle(ColorMix("color-brand-danger", 55, "color-border")),
                                          lineWidth: SidePaneWeb.hairline))
                        .contentShape(Rectangle())
                }
                .buttonStyle(BareButtonStyle())
                .disabled(!primary.enabled)
            }
        }
    }

    private func footerRow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: Metric.spacing("sm")) { content() }
            .padding(.horizontal, Metric.spacing("lg"))
            .padding(.vertical, 10)
            .background(ThemeColor("color-bg-sidebar"))
            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    private func footerButton(_ title: String, color: String, filled: Bool, ink: ThemeColor? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // .editFooterSaveButton: filled with the accent, its text readable on it.
            Text(title).font(Metric.font("sm", weight: .heavy))
                .foregroundStyle(filled ? AnyShapeStyle(Color(hex: ThemeColors.textColor(on: color))) : AnyShapeStyle(ink ?? Palette.textPrimary))
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: Self.footerButtonHeight)
                .background(filled ? AnyShapeStyle(Color(hex: color)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Color(hex: color), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
    }

    private func footerButton(_ title: String, color: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Metric.font("sm", weight: .heavy)).foregroundStyle(Palette.textPrimary).lineLimit(1)
                .padding(.horizontal, 15)
                .frame(minWidth: 134, minHeight: Self.footerButtonHeight)
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Color(hex: color), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// NoteComposer in the goal panel's footer: single-row input + template icon + paperclip attachment menu,
/// aligned with mobile web's NoteQuickAdd.
struct GoalNoteComposer: View {
    let app: AppModel
    let rootId: String
    var placeholder: String = "Add a goal note..."
    let submit: (String, [JSONValue]) async throws -> Void
    @State private var text = ""
    @State private var attachments: [JSONValue] = []
    @State private var sending = false
    @State private var pickingPhotos = false
    @State private var pickingFile = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var uploading = false
    @State private var uploadError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(attachments.enumerated()), id: \.offset) { idx, item in
                            HStack(spacing: Metric.spacing("xs")) {
                                Text(item["name"]?.string ?? "Attachment").font(Metric.font("2xs")).lineLimit(1)
                                Button { attachments.remove(at: idx) } label: {
                                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, Metric.spacing("sm")).padding(.vertical, Metric.spacing("xs"))
                            .background(Palette.cardAlt, in: Capsule())
                            .overlay(Capsule().strokeBorder(Palette.border))
                        }
                    }
                }
            }
            if let uploadError {
                Text(uploadError).font(Metric.font("2xs")).foregroundStyle(Palette.danger)
            }
            HStack(spacing: Metric.spacing("sm")) {
                TextField(placeholder, text: $text, axis: .vertical)
                    .inputFont(14)
                    .lineLimit(1...5)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .padding(.vertical, Metric.spacing("sm"))
                    .inputBox(height: 40)
                    .disabled(sending)
                let canSend = (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty) && !sending && !uploading
                Button(action: send) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(canSend ? Palette.brand : Palette.textMuted)
                        .frame(width: 38, height: 40)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel("Add note")
                Menu {
                    Button { pickingPhotos = true } label: { Label("Photo or Video", systemImage: "photo.on.rectangle") }
                    Button { pickingFile = true } label: { Label("Audio or File", systemImage: "waveform") }
                    Divider()
                    Menu("Note Templates") {
                        ForEach(SessionNoteComposer.builtInTemplates, id: \.title) { tmpl in
                            Button(tmpl.title) {
                                text = text.isEmpty ? tmpl.body : "\(text)\n\(tmpl.body)"
                            }
                        }
                    }
                } label: {
                    Group {
                        if uploading {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "paperclip")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Palette.brand)
                        }
                    }
                    .frame(width: 38, height: 40)
                    .background(Palette.input, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
                }
                .disabled(uploading || attachments.count >= Media.maxAttachments)
                .accessibilityLabel("Attach media")
            }
        }
        .photosPicker(isPresented: $pickingPhotos, selection: $photoItems,
                      maxSelectionCount: max(1, Media.maxAttachments - attachments.count),
                      matching: .any(of: [.images, .videos]))
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            photoItems = []
            for item in items { Task { await uploadPhoto(item) } }
        }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.image, .movie, .audio]) { result in
            guard case .success(let url) = result else { return }
            Task { await uploadFile(url) }
        }
    }

    private func send() {
        let content = text
        let files = attachments
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !files.isEmpty else { return }
        sending = true
        Task {
            do {
                try await submit(content, files)
                text = ""
                attachments = []
            } catch {}
            sending = false
        }
    }

    private func uploadPhoto(_ item: PhotosPickerItem) async {
        uploading = true; uploadError = nil
        defer { uploading = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { return }
            let type = item.supportedContentTypes.first
            try await uploadData(name: "attachment-\(Int(Date().timeIntervalSince1970)).\(type?.preferredFilenameExtension ?? "jpg")",
                                 mime: type?.preferredMIMEType ?? "image/jpeg", data: data)
        } catch { uploadError = error.localizedDescription }
    }

    private func uploadFile(_ url: URL) async {
        uploading = true; uploadError = nil
        defer { uploading = false }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            try await uploadData(name: url.lastPathComponent, mime: mime, data: data)
        } catch { uploadError = error.localizedDescription }
    }

    private func uploadData(name: String, mime: String, data: Data) async throws {
        let connections = Media.connections(app)
        await connections.load()
        guard let provider = Media.destination(connections.value) else {
            uploadError = "Connect Google Drive or Dropbox in Settings → Cloud Storage."
            return
        }
        let asset = try await Media.upload(app, rootId: rootId, provider: provider, name: name, mimeType: mime, data: data)
        if asset != .null { attachments.append(asset) }
    }
}
