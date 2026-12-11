import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// SessionActivityItem.module.css and MetricValueEditor.module.css one-off measurements.
private enum SessionCardWeb {
    static let none: CGFloat = 0
    static let hairline: CGFloat = 1
    static let goalLinkIconSize: CGFloat = 14 // web: client/src/components/sessionDetail/InstanceGoalLinkControl.jsx GoalIcon size
    static let optionsMenuWidth: CGFloat = 240 // web: client/src/components/sessionDetail/SessionActivityItemView.jsx useAnchoredMenuController maxWidth
    static let optionsMenuMargin: CGFloat = 8 // web: client/src/hooks/useAnchoredPortalPosition.js margin
    static let closeGlyphSize: CGFloat = 14
    static let touchTarget: CGFloat = 44
    static let removeSetTarget: CGFloat = 40
    static let closeTopOffset: CGFloat = 9
    static let headerTrailingClearance: CGFloat = 30
    static let sectionGap: CGFloat = 10
    static let railWidth: CGFloat = 36
    static let railButtonHeight: CGFloat = 30
    static let railChevronSize: CGFloat = 11
    static let tightRadius: CGFloat = 3
    static let planRadius: CGFloat = 6
    static let metaGap: CGFloat = 6
    static let goalIconSize: CGFloat = 12
    static let optionsWidth: CGFloat = 28
    static let optionsHeight: CGFloat = 28 // web: client/src/components/sessionDetail/SessionActivityItem.module.css .editDefinitionButton
    /// .editDefinitionButton: 28 × 28; .activityHeaderActions' gap.
    static let headerButtonSide: CGFloat = 28 // web: client/src/components/sessionDetail/SessionActivityItem.module.css .editDefinitionButton
    static let headerActionGap: CGFloat = 6 // web: client/src/components/sessionDetail/SessionActivityItem.module.css .activityHeaderActions
    static let notesBottomGap: CGFloat = 10 // web: client/src/components/sessionDetail/SessionActivityItem.module.css .notesTimelineContainer
    static let inputPadH: CGFloat = 7
    static let fieldHeight: CGFloat = 36
    static let fieldLabelSize: CGFloat = 9
    static let monoClockSize: CGFloat = 11
    static let playIconSize: CGFloat = 11
    static let checkIconSize: CGFloat = 7
    static let planLabelSize: CGFloat = 10
    static let addSetPadH: CGFloat = 15
    static let notesTopGap: CGFloat = 20
    static let setIndexTopPad: CGFloat = 6
    static let setIndexHeight: CGFloat = 25 // web: client/src/components/sessionDetail/SessionActivityItem.module.css .setNumber
    static let setRowPadV: CGFloat = 10.5 // web: client/src/components/sessionDetail/SessionActivityItem.module.css .setRow
    static let unitMinWidth: CGFloat = 36 // web: client/src/components/sessionDetail/SessionActivityItem.module.css .metricUnit
    static let cascadeMinHeight: CGFloat = 28
    static let metricLabelWidth: CGFloat = 112
    static let selectWidth: CGFloat = 112
    static let metricInputWidth: CGFloat = 96
    static let metricFieldHeight: CGFloat = 35
    /// .metricInputContainer at phone width: label 1fr, value 1.2fr (at least 88), unit a fixed column, so every
    /// set's fields line up; 8 between them.
    static let metricValueMin: CGFloat = 88 // web: client/src/components/sessionDetail/SessionActivityItem.module.css .metricInputContainer
    static let metricValueShare: CGFloat = 1.2 // web: client/src/components/sessionDetail/SessionActivityItem.module.css .metricInputContainer
    static let metricUnitColumn: CGFloat = 48 // web: client/src/components/sessionDetail/SessionActivityItem.module.css .metricInputContainer
    static let metricColumnGap: CGFloat = 8 // web: client/src/components/sessionDetail/SessionActivityItem.module.css .metricInputContainer
    static let setNumberColumn: CGFloat = 28 // web: client/src/components/sessionDetail/SessionActivityItem.module.css .setNumber
    static let cascadePadV: CGFloat = 2 // web: client/src/components/common/MetricCascadeButton.module.css .button
    static let cascadePadH: CGFloat = 6 // web: client/src/components/common/MetricCascadeButton.module.css .button
    static let chevronSize: CGFloat = 10
    static let mathKeyWidth: CGFloat = 30
    static let mathKeyHeight: CGFloat = 32
    static let mathToggleWidth: CGFloat = 36
    static let adjustRowHeight: CGFloat = 14
    static let timeFieldFontSize: CGFloat = 16
}

/// SessionActivityItem(View).jsx at phone width: the order rail and name, the start/stop/duration
/// fields with Start, Reset and Complete, then its sets (or single metrics), totals and notes.
struct SessionActivityCard: View {
    let model: SessionDetailModel
    let instance: JSONValue
    let sectionIndex: Int
    let itemIndex: Int
    let itemCount: Int
    let position: Int?
    let run: (@escaping () async throws -> Void) -> Void
    let startTimer: (String, Double?) -> Void
    @State private var target = ""
    @State private var targetError: String?
    @State private var confirmingDelete = false
    @State private var autoCompleted = false
    @State private var showingOptions = false
    @State private var editingDefinition = false
    @State private var associatingGoals = false
    @Environment(\.colorScheme) private var scheme
    @Environment(AppModel.self) private var app

    private var id: String { instance["id"]?.string ?? "" }
    private var definition: JSONValue? { model.definition(for: instance) }
    private var selected: Bool { model.selectedInstanceId == id }
    private var started: Bool { instance["time_start"]?.string != nil }
    private var running: Bool { SessionDetailModel.isRunning(instance) }
    private var done: Bool { instance["time_stop"]?.string != nil || instance["completed"]?.bool == true }
    private var hasSets: Bool { instance["has_sets"]?.bool ?? definition?["has_sets"]?.bool ?? false }
    private var metricDefinitions: [JSONValue] { definition?["metric_definitions"]?.array ?? [] }
    private var hasMetrics: Bool { !metricDefinitions.isEmpty }
    private var splits: [JSONValue] { MetricValues.hasSplits(definition) ? definition?["split_definitions"]?.array ?? [] : [] }
    private var comparison: JSONValue? { model.progress(for: instance) }
    private var deltaMode: String {
        for mode in [definition?["delta_display_mode"]?.string] where mode == "percent" || mode == "absolute" { return mode! }
        return "percent"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionCardWeb.none) {
            VStack(alignment: .leading, spacing: SessionCardWeb.sectionGap) {
                header
                if !model.isQuick { timer }
            }
            .padding(.horizontal, Metric.spacing("sm"))
            content.padding(.top, Metric.spacing("md"))
        }
        .padding(.vertical, Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        // .activityCardSelected on a phone: success at 10% over the card, and a success line all round (::after).
        .background(selected ? AnyShapeStyle(ColorMix("color-brand-success", 10, "color-bg-card-alt")) : AnyShapeStyle(Palette.cardAlt))
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: SessionCardWeb.hairline) }
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: SessionCardWeb.hairline) }
        .overlay { if selected { Rectangle().strokeBorder(Palette.success, lineWidth: SessionCardWeb.hairline).allowsHitTesting(false) } }
        // handleActivityCardClick: a tap anywhere on the card chooses the activity (its controls keep their own taps).
        .contentShape(Rectangle())
        .onTapGesture { select(nil) }
        .onChange(of: selected) { _, now in
            if now { DispatchQueue.main.async { Perf.finish("select-activity") } }
        }
        .overlay(alignment: .topTrailing) {
            if !model.isQuick {
                Button {
                    if model.notes(for: id).isEmpty { run { try await model.removeActivity(id) } } else { confirmingDelete = true }
                } label: {
                    CloseGlyph().stroke(Palette.textSecondary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .frame(width: SessionCardWeb.closeGlyphSize, height: SessionCardWeb.closeGlyphSize)
                        .frame(width: SessionCardWeb.touchTarget, height: SessionCardWeb.touchTarget).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete activity")
                .padding(.top, SessionCardWeb.closeTopOffset).padding(.trailing, Metric.spacing("sm"))
            }
        }
        .paritySurface(selected ? "card" : nil)
        .confirmationDialog("Delete this activity and its notes?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { run { try await model.removeActivity(id) } }
        }
        .onChange(of: running ? model.seconds(instance, at: .now) >= (instance["target_duration_seconds"]?.number ?? .infinity) : false) { _, reached in
            // A countdown completes itself when it reaches its target.
            guard reached, !autoCompleted else { return }
            autoCompleted = true
            run { try await model.complete(id) }
        }
        .task(id: "\(id):\(hasMetrics)") {
            guard hasMetrics, comparison == nil else { return }
            await model.loadProgress(for: id)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: Metric.spacing("md")) {
            orderRail
            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                let tags = instance["tags"]?.array ?? []
                // .activityNameFlex: the name, then .activityHeaderActions (edit, options, goal link, tags), wrapping.
                FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: Metric.spacing("xs")) {
                    Text(definition?["name"]?.string ?? instance["name"]?.string ?? "")
                        .font(Metric.font("lg", weight: .bold)).foregroundStyle(Palette.success)
                        .lineHeight(16, 24.8)
                        .fixedSize(horizontal: false, vertical: true)
                        // VoiceOver selects the activity by its name; the header's controls keep their own actions.
                        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction(.default) { select(nil) }
                    if selected || !tags.isEmpty {
                        FlowLayout(spacing: SessionCardWeb.headerActionGap, lineSpacing: SessionCardWeb.headerActionGap) {
                            if selected, definition?["id"]?.string != nil { editDefinitionButton }
                            if selected { optionsMenu }
                            if selected, let scope = model.goalScope { goalLinkControl(scope) }
                            if !model.isQuick && definition != nil {
                                SessionTagEditor(model: model, instance: instance, tags: tags, editable: selected, run: run)
                            }
                        }
                    }
                }
                meta
                if let description = definition?["description"]?.string, !description.isEmpty {
                    Text(description).font(Metric.font("xs")).foregroundStyle(Palette.textMuted).lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.trailing, SessionCardWeb.headerTrailingClearance)
    }

    /// Chooses this activity (and `set`). A tap on the card outside a field also leaves the field, as a tap off an
    /// input blurs it on the web; a field choosing its own activity as it's focused doesn't (`endEditing: false`).
    private func select(_ set: Int?, endEditing: Bool = true) {
        if endEditing { dismissKeyboard() }
        if !selected { Perf.mark("select-activity", "select-activity") }
        model.selectActivity(id, setIndex: set)
    }

    /// SessionItemOrderRail: up and down, then "#n".
    private var orderRail: some View {
        VStack(spacing: Metric.spacing("2xs")) {
            railButton(up: true, enabled: itemIndex > 0)
            railButton(up: false, enabled: itemIndex < itemCount - 1)
            Text("#\(position ?? 0)").font(Metric.font("2xs", weight: .bold)).foregroundStyle(Palette.textMuted)
                .padding(.top, Metric.spacing("xs"))
        }
        .frame(width: SessionCardWeb.railWidth)
    }

    private func railButton(up: Bool, enabled: Bool) -> some View {
        Button {
            run { try await model.reorder(section: sectionIndex, item: itemIndex, up: up) }
        } label: {
            Image(systemName: up ? "chevron.up" : "chevron.down").font(.system(size: SessionCardWeb.railChevronSize, weight: .semibold))
                .foregroundStyle(enabled ? AnyShapeStyle(Palette.success) : AnyShapeStyle(ThemeColor("color-border-hover")))
                .frame(width: SessionCardWeb.railWidth, height: SessionCardWeb.railButtonHeight)
                .background(enabled ? AnyShapeStyle(Palette.input) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: SessionCardWeb.tightRadius))
                .overlay(RoundedRectangle(cornerRadius: SessionCardWeb.tightRadius).strokeBorder(Palette.border, lineWidth: SessionCardWeb.hairline))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(up ? "Move up" : "Move down")
    }

    /// The group, "Avg 11m" and the goals it counts toward.
    @ViewBuilder private var meta: some View {
        let group = definition?["group_id"]?.string.map { ActivityCardContent.breadcrumb($0, groups: model.groups) }.flatMap { $0.isEmpty ? nil : $0 }
            ?? instance["group_name"]?.string
        let average = model.average(for: instance)
        let goals = model.lowestGoals(for: instance)
        if group != nil || average != nil || !goals.isEmpty {
            HStack(spacing: SessionCardWeb.metaGap) {
                if let group { Text(group) }
                if group != nil && average != nil { Text("•") }
                if let average { Text("Avg \(average)") }
                if !goals.isEmpty && (group != nil || average != nil) { Text("•") }
                ForEach(goals, id: \.self) { goal in
                    let dark = scheme == .dark
                    GoalIcon(shape: model.levels.icon(for: goal), color: Color(hex: model.levels.color(for: goal, dark: dark)),
                             secondaryColor: Color(hex: model.levels.secondaryColor(for: goal, dark: dark)), isSmart: false, size: SessionCardWeb.goalIconSize)
                        .frame(width: SessionCardWeb.goalIconSize, height: SessionCardWeb.goalIconSize)
                        .accessibilityLabel(goal["name"]?.string ?? "Goal")
                }
            }
            .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            .lineHeight(12, 18.6)
            .onTapGesture {
                if definition?["id"]?.string != nil { associatingGoals = true }
            }
            .fgModal(isPresented: $associatingGoals) {
                if let definition {
                    ActivityAssociationSheet(model: model, definition: definition, run: run, close: { associatingGoals = false })
                }
            }
        }
    }

    /// "···": the web's DropdownMenu (SessionActivityItemView .instanceOptionsMenu), 240pt at the button's
    /// right edge (useAnchoredMenuController).
    /// .editDefinitionButton: the activity's definition, in the activity builder.
    private var editDefinitionButton: some View {
        Button { editingDefinition = true } label: {
            FGIcon(WebIcons.editPencil, size: 14).foregroundStyle(Palette.textMuted)
                .frame(width: SessionCardWeb.headerButtonSide, height: SessionCardWeb.headerButtonSide)
                .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: SessionCardWeb.hairline))
                .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        .accessibilityLabel("Edit \(definition?["name"]?.string ?? "activity")")
        .fgModal(isPresented: $editingDefinition) {
            let activities = ActivitiesModel(app: app, rootId: model.rootId)
            ActivityBuilderSheet(model: activities, editing: definition, seed: definition, copy: false)
                .task { await activities.observe() }
        }
    }

    private var optionsMenu: some View {
        let definitionId = instance["activity_definition_id"]?.string ?? ""
        let loadingPrevious = model.loadingPrevious.contains(definitionId) || model.previousInstance[definitionId] == nil
        let previous = model.previousInstance[definitionId] ?? nil
        return Button { showingOptions.toggle() } label: {
            FGText("···", size: .xs, tone: .muted)
                .frame(width: SessionCardWeb.optionsWidth, height: SessionCardWeb.optionsHeight)
                .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: SessionCardWeb.hairline))
        }
        .buttonStyle(BareButtonStyle())
        .touchArea(8) { showingOptions.toggle() }
        .accessibilityLabel("\(definition?["name"]?.string ?? "Activity") options")
        .task(id: definitionId) { await model.loadPrevious(for: definitionId) }
        .fgDropdown(isPresented: $showingOptions, width: SessionCardWeb.optionsMenuWidth, align: .right, margin: SessionCardWeb.optionsMenuMargin) {
            FGDropdownMenu {
                FGDropdownMenuItem("Duplicate instance", first: true) { choose { try await model.duplicate(instance, section: sectionIndex) } }
                FGDropdownMenuItem(loadingPrevious ? "Loading previous values…" : "Copy values from previous instance") {
                    choose { try await model.copyPreviousValues(into: instance) }
                }
                .disabled(previous == nil)
                FGDropdownMenuItem("Clear logged values") { choose { try await model.clearValues(instance) } }
                if !model.isQuick {
                    FGDropdownMenuItem("Delete from session", danger: true) { choose { try await model.removeActivity(id) } }
                }
            }
        }
    }

    /// InstanceGoalLinkControl: with activities scoped to a goal, the chosen activity links itself to that goal
    /// (this instance only), or drops the link.
    private func goalLinkControl(_ scope: SessionDetailModel.GoalScope) -> some View {
        let goal = scope.goal
        let goalId = goal["id"]?.string ?? ""
        let name = goal["name"]?.string ?? "goal"
        let linked = (instance["associated_goal_ids"]?.array ?? []).contains { $0.string == goalId }
        let dark = scheme == .dark
        return Button {
            run { try await model.setGoalLink(instance, goalId: goalId, linked: !linked) }
        } label: {
            GoalIcon(shape: model.levels.icon(for: goal), color: Color(hex: model.levels.color(for: goal, dark: dark)),
                     secondaryColor: Color(hex: model.levels.secondaryColor(for: goal, dark: dark)), isSmart: false,
                     size: SessionCardWeb.goalLinkIconSize)
                .opacity(linked ? 1 : 0.45)
        }
        .buttonStyle(.fgIcon(.subtle, size: .sm))
        .accessibilityLabel(linked ? "Remove instance association with \(name)" : "Associate with \(name)")
        .accessibilityAddTraits(linked ? .isSelected : [])
    }

    /// An option closes the menu, then acts (handleOptionAction).
    private func choose(_ action: @escaping () async throws -> Void) {
        showingOptions = false
        run(action)
    }

    // MARK: Timer

    private var timer: some View {
        VStack(alignment: .leading, spacing: SessionCardWeb.sectionGap) {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                SessionTimeField(label: "Start", value: instance["time_start"]?.string, counterpart: instance["time_stop"]?.string,
                                 timeZone: model.timeZone, enabled: true, adjustable: selected) { date in
                    run { try await model.setTime(id, field: "time_start", to: date) }
                }
                SessionTimeField(label: "Stop", value: instance["time_stop"]?.string, counterpart: instance["time_start"]?.string,
                                 timeZone: model.timeZone, enabled: started, adjustable: selected) { date in
                    run { try await model.setTime(id, field: "time_stop", to: date) }
                }
                durationField
            }
            HStack(spacing: Metric.spacing("sm")) { timerActions }
        }
    }

    @ViewBuilder private var durationField: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
            if !started {
                fieldLabel("Duration")
                TextField("30m", text: $target)
                    .inputFont(11)
                    .padding(.horizontal, SessionCardWeb.inputPadH).frame(height: SessionCardWeb.fieldHeight)
                    .background(Palette.input, in: RoundedRectangle(cornerRadius: SessionCardWeb.tightRadius))
                    .overlay(RoundedRectangle(cornerRadius: SessionCardWeb.tightRadius).strokeBorder(targetError == nil ? Palette.border : Palette.danger, lineWidth: SessionCardWeb.hairline))
                    .onChange(of: target) { targetError = nil }
                    .accessibilityLabel("Target duration")
                if let targetError {
                    Text(targetError).font(Metric.font("2xs")).foregroundStyle(Palette.danger)
                } else if let seconds = MetricValues.targetDuration(target) {
                    Text("Countdown \(MetricValues.clock(seconds))").font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
                }
            } else {
                let countdown = running ? instance["target_duration_seconds"]?.number : nil
                fieldLabel(countdown != nil ? "Remaining" : "Duration")
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let elapsed = model.seconds(instance, at: context.date)
                    let remaining = countdown.map { max(0, $0 - elapsed) }
                    Text(MetricValues.clock(remaining ?? elapsed))
                        .font(.system(size: SessionCardWeb.monoClockSize, design: .monospaced)).monospacedDigit()
                        .foregroundStyle(remaining.map { $0 <= 10 } == true ? AnyShapeStyle(Palette.danger)
                                         : running ? AnyShapeStyle(Palette.success) : AnyShapeStyle(Palette.textMuted))
                        .frame(maxWidth: .infinity, minHeight: SessionCardWeb.fieldHeight)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: SessionCardWeb.tightRadius))
                        .overlay(RoundedRectangle(cornerRadius: SessionCardWeb.tightRadius).strokeBorder(Palette.border, lineWidth: SessionCardWeb.hairline))
                }
            }
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text.uppercased()).font(Metric.font(size: SessionCardWeb.fieldLabelSize)).foregroundStyle(Palette.textMuted).lineHeight(9, 10.8)
    }

    @ViewBuilder private var timerActions: some View {
        if !started {
            Button {
                let trimmed = target.trimmingCharacters(in: .whitespaces)
                let seconds = trimmed.isEmpty ? nil : MetricValues.targetDuration(trimmed)
                if !trimmed.isEmpty && seconds == nil { targetError = TimeExpression.durationHint; return }
                autoCompleted = false
                startTimer(id, seconds)
            } label: {
                HStack(spacing: Metric.spacing("xs")) {
                    Image(systemName: "play.fill").font(.system(size: SessionCardWeb.playIconSize))
                    Text("Start")
                }
                .font(Metric.font("sm", weight: .medium)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: SessionCardWeb.fieldHeight)
                .background(Palette.brand, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            }
            .buttonStyle(.plain)
            completeButton
        } else {
            Button {
                autoCompleted = false
                target = ""
                run { try await model.resetTimer(id) }
            } label: {
                FGText("↺ Reset", size: .sm, tone: .muted)
                    .frame(maxWidth: .infinity, minHeight: SessionCardWeb.fieldHeight)
                    .overlay(RoundedRectangle(cornerRadius: SessionCardWeb.tightRadius).strokeBorder(Palette.textMuted, lineWidth: SessionCardWeb.hairline))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if done { completedStatus } else { completeButton }
        }
    }

    private var completeButton: some View {
        Button { run { try await model.complete(id) } } label: {
            Text("✓ Complete").font(Metric.font("sm", weight: .medium)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: SessionCardWeb.fieldHeight)
                .background(Palette.success, in: RoundedRectangle(cornerRadius: SessionCardWeb.tightRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(started ? "Complete activity" : "Instant complete")
    }

    private var completedStatus: some View {
        HStack(spacing: Metric.spacing("xs")) {
            Circle().fill(ColorMix("color-brand-success", 16, "transparent"))
                .overlay(Circle().strokeBorder(ColorMix("color-brand-success", 55, "transparent"), lineWidth: SessionCardWeb.hairline))
                .overlay(Image(systemName: "checkmark").font(.system(size: SessionCardWeb.checkIconSize, weight: .bold)).foregroundStyle(Palette.success))
                .frame(width: SessionCardWeb.closeGlyphSize, height: SessionCardWeb.closeGlyphSize)
            FGText("Completed", size: .sm, tone: .success, weight: .medium)
        }
        .frame(maxWidth: .infinity, minHeight: SessionCardWeb.fieldHeight)
        .overlay(RoundedRectangle(cornerRadius: SessionCardWeb.tightRadius).strokeBorder(Palette.success, lineWidth: SessionCardWeb.hairline))
        .accessibilityElement(children: .combine)
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: SessionCardWeb.none) {
            // ActivityPlanNote: the plan's note for this activity, at the top of its card.
            if let note = instance["prescription"]?["notes"]?.string, !note.isEmpty {
                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                    Text("From plan").font(Metric.font(size: SessionCardWeb.planLabelSize, weight: .bold)).tracking(0.4).foregroundStyle(Palette.brand)
                    FGText(note, size: .sm)
                }
                .padding(Metric.spacing("sm"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ColorMix("color-brand-primary", 8, "color-bg-card"), in: RoundedRectangle(cornerRadius: SessionCardWeb.planRadius))
                .padding(.horizontal, Metric.spacing("sm")).padding(.bottom, SessionCardWeb.sectionGap)
            }
            if hasSets {
                VStack(spacing: Metric.spacing("sm")) {
                    ForEach(Array(model.sets(instance).enumerated()), id: \.offset) { index, set in setRow(set, index: index) }
                }
                Button { run { try await model.addSet(instance) } } label: {
                    FGText("+ Add Set", size: .xs, tone: .secondary, weight: .medium)
                        .padding(.horizontal, SessionCardWeb.addSetPadH).frame(minHeight: SessionCardWeb.touchTarget)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: SessionCardWeb.hairline, dash: [3, 3])))
                }
                .buttonStyle(.plain)
                .padding(.top, SessionCardWeb.sectionGap)
                summary.padding(.top, Metric.spacing("sm"))
            } else if hasMetrics {
                VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                    if splits.isEmpty {
                        ForEach(metricDefinitions, id: \.self) { metric in singleMetricRow(metric, split: nil, label: metric["name"]?.string ?? "") }
                    } else {
                        ForEach(splits, id: \.self) { split in
                            Text(split["name"]?.string ?? "").font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textSecondary)
                            ForEach(metricDefinitions, id: \.self) { metric in
                                singleMetricRow(metric, split: split["id"]?.string, label: metric["name"]?.string ?? "")
                            }
                        }
                    }
                }
                .padding(.horizontal, Metric.spacing("sm"))
            } else {
                Text(model.isQuick ? "This activity is completed when you complete the quick session." : "Track activity based on completion checkbox above.")
                    .font(Metric.font("sm")).italic().foregroundStyle(Palette.textMuted).lineHeight(13, 20.15)
                    .padding(.horizontal, Metric.spacing("sm"))
            }
            if !model.isQuick {
                SessionActivityNotes(model: model, instance: instance, run: run).padding(.top, SessionCardWeb.notesTopGap)
            }
        }
    }

    private func setRow(_ set: JSONValue, index: Int) -> some View {
        let metrics = set["metrics"]?.array ?? []
        let setSelected = selected && model.selectedSetIndex == index
        let yields = setYields
        return HStack(alignment: .top, spacing: Metric.spacing("sm")) {
            Button {
                select(model.selectedSetIndex == index && selected ? nil : index)
            } label: {
                FGText("#\(index + 1)", size: .xs, tone: .muted, weight: .bold)
                    .lineHeight(12, 18.6)
                    .padding(.top, SessionCardWeb.setIndexTopPad)
                    .fixedSize()
                    .frame(width: SessionCardWeb.setNumberColumn, height: SessionCardWeb.setIndexHeight, alignment: .bottomLeading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(BareButtonStyle())
            .accessibilityLabel("Set \(index + 1)")
            .accessibilityAddTraits(setSelected ? .isSelected : [])
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                    if splits.isEmpty {
                        ForEach(metricDefinitions, id: \.self) { metric in
                            metricRow(metric, split: nil, value: MetricValues.value(metrics, metricId: metric["id"]?.string ?? "", splitId: nil),
                                      hint: ProgressHint.text(metricId: metric["id"]?.string ?? "", setIndex: index, comparison: comparison, mode: deltaMode, completed: done),
                                      setIndex: index) { typed in
                                run {
                                    try await model.setMetric(instance, set: index, metric: metric, split: nil, typed: typed)
                                    await model.loadProgress(for: id, force: true)
                                }
                            }
                        }
                    } else {
                        ForEach(splits, id: \.self) { split in
                            // .splitContainer at phone width: its label over its metrics, ruled above and below.
                            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                                // .splitLabel: 2xs, bold, secondary.
                                FGText(split["name"]?.string ?? "", size: .xxs, tone: .secondary, weight: .bold)
                                ForEach(metricDefinitions, id: \.self) { metric in
                                    let splitId = split["id"]?.string
                                    metricRow(metric, split: splitId,
                                              value: MetricValues.value(metrics, metricId: metric["id"]?.string ?? "", splitId: splitId),
                                              hint: ProgressHint.text(metricId: metric["id"]?.string ?? "", setIndex: index, comparison: comparison, mode: deltaMode, completed: done),
                                              setIndex: index) { typed in
                                        run {
                                            try await model.setMetric(instance, set: index, metric: metric, split: splitId, typed: typed)
                                            await model.loadProgress(for: id, force: true)
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, Metric.spacing("xs"))
                            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: SessionCardWeb.hairline) }
                            .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: SessionCardWeb.hairline) }
                        }
                    }
                }
                if let note = instance["prescription"]?["sets"]?.array.flatMap({ $0.indices.contains(index) ? $0[index]["notes"]?.string : nil }) {
                    Text(note).font(Metric.font("xs")).italic().foregroundStyle(Palette.textSecondary)
                }
                if let yield = yields[index] {
                    HStack(spacing: SessionCardWeb.none) {
                        Text("Yield: \(ProgressAggregations.format(yield))").font(Metric.font("sm", weight: .semibold))
                            .foregroundStyle(Palette.textSecondary)
                        if comparison?["is_first_instance"]?.bool != true, let previous = previousYields[index],
                           let delta = ProgressHint.total(current: yield, previous: previous, mode: deltaMode) {
                            Text(" \(delta.label)").font(Metric.font("2xs", weight: .semibold))
                                .foregroundStyle(delta.improved ? Palette.success : Palette.danger)
                        }
                    }
                }
                if index < model.sets(instance).count - 1 { cascadeButtons(set, index: index) }
                let setTags = set["tags"]?.array ?? []
                if let setId = set["id"]?.string, !model.isQuick, definition != nil, setSelected || !setTags.isEmpty {
                    SessionTagEditor(model: model, instance: instance, setId: setId, tags: setTags,
                                     inherited: set["inherited_tags"]?.array ?? instance["tags"]?.array ?? [], editable: setSelected, run: run)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { run { try await model.removeSet(instance, at: index) } } label: {
                CloseGlyph().stroke(Palette.textMuted, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(width: SessionCardWeb.closeGlyphSize, height: SessionCardWeb.closeGlyphSize)
                    .frame(width: SessionCardWeb.removeSetTarget, height: SessionCardWeb.removeSetTarget).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove set")
        }
        .padding(.vertical, SessionCardWeb.setRowPadV).padding(.horizontal, Metric.spacing("sm"))
        // .setRow on a phone: square, and when chosen .setRowSelected's success tint and line all round.
        .background(setSelected ? AnyShapeStyle(ColorMix("color-brand-success", 10, "color-bg-card-alt")) : AnyShapeStyle(Palette.input))
        .overlay { if setSelected { Rectangle().strokeBorder(Palette.success, lineWidth: SessionCardWeb.hairline).allowsHitTesting(false) } }
        .contentShape(Rectangle())
        .onTapGesture { select(model.selectedSetIndex == index && selected ? nil : index) }
    }

    /// MetricCascadeButton: "↓ 162 bpm" fills the following empty sets with this one's value.
    @ViewBuilder private func cascadeButtons(_ set: JSONValue, index: Int) -> some View {
        let next = model.sets(instance)[index + 1]["metrics"]?.array ?? []
        let metrics = set["metrics"]?.array ?? []
        let rows: [(metric: JSONValue, split: String?, value: JSONValue)] = (splits.isEmpty ? [nil] : splits.map { $0["id"]?.string }).flatMap { split in
            metricDefinitions.compactMap { metric -> (JSONValue, String?, JSONValue)? in
                let id = metric["id"]?.string ?? ""
                guard let value = MetricValues.value(metrics, metricId: id, splitId: split), !MetricValues.isEmpty(value),
                      MetricValues.isEmpty(MetricValues.value(next, metricId: id, splitId: split)) else { return nil }
                return (metric, split, value)
            }
        }
        if !rows.isEmpty {
            // .cascadeButtonsContainer at phone width: their own row, sm apart, wrapping.
            FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: Metric.spacing("sm")) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    // MetricCascadeButton: "Cascade Lbs" ("Cascade Value" without a unit), copying this set's value into the
                    // following empty sets.
                    let unit = row.metric["unit"]?.string.flatMap { $0.isEmpty ? nil : $0 }
                    Button {
                        run { try await model.cascade(instance, from: index, metricId: row.metric["id"]?.string ?? "", split: row.split, value: row.value) }
                    } label: {
                        FGText("Cascade \(unit ?? "Value")", size: .xxs, tone: .secondary)
                            .lineLimit(1).fixedSize()
                            .padding(.vertical, SessionCardWeb.cascadePadV).padding(.horizontal, SessionCardWeb.cascadePadH)
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: SessionCardWeb.hairline))
                    }
                    .buttonStyle(.plain)
                    .touchArea(8) { run { try await model.cascade(instance, from: index, metricId: row.metric["id"]?.string ?? "", split: row.split, value: row.value) } }
                    .accessibilityHint("Copy \(MetricValues.inputText(row.metric, row.value))\(unit.map { " " + $0 } ?? "") to subsequent empty sets")
                }
            }
        }
    }

    /// MetricValueEditor in its row (.metricInputContainer at phone width): the name, the value, the unit, then its
    /// history and plan on the line under them. Inside a split the name, unit and hints are 2xs (.metricLabel,
    /// .metricUnit, .metricInlineProgress); otherwise sm (.metricLabelLarge, .metricUnitLarge, .metricMetaLarge).
    private func metricRow(_ metric: JSONValue, split: String?, value: JSONValue?, hint: (label: String, tone: ProgressHint.Tone)?,
                           setIndex: Int? = nil, commit: @escaping (String) -> Void) -> some View {
        let planned = Prescription.planned(instance["prescription"].present, metricId: metric["id"]?.string ?? "", setIndex: setIndex, splitId: split)
        let small = split != nil
        let textSize: FGText.Size = small ? .xxs : .sm
        return VStack(alignment: .leading, spacing: SessionCardWeb.metaGap) {
            MetricRowLayout(gap: SessionCardWeb.metricColumnGap, unit: SessionCardWeb.metricUnitColumn,
                            valueMin: SessionCardWeb.metricValueMin, valueShare: SessionCardWeb.metricValueShare) {
                FGText(metric["name"]?.string ?? "", size: textSize, tone: small ? .muted : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                MetricField(definition: metric, value: value, commit: commit) { select(model.selectedSetIndex, endEditing: false) }
                FGText(metric["unit"]?.string ?? "", size: textSize, tone: .muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if hint != nil || planned != nil {
                // .metricHints: under the row, wrapping, xs apart vertically and sm across.
                FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: Metric.spacing("xs")) {
                    if let hint {
                        let isLast = hint.label.hasPrefix("(last ")
                        // .metricInlinePrevious (secondary) for the last value; .metricInlineProgress (600) for a change.
                        FGText(hint.label, size: textSize,
                               tone: isLast ? .secondary : hint.tone == .improved ? .success : hint.tone == .regressed ? .danger : .muted,
                               weight: isLast ? .normal : .semibold)
                    }
                    // PlannedValueChip: "(plan 105)", coloured once a value is entered.
                    if let planned {
                        let state = Prescription.evaluate(planned: planned, actual: value, higherIsBetter: metric["higher_is_better"]?.bool)
                        Text("(plan \(Prescription.format(planned, precision: MetricValues.precision(metric))))")
                            .font(Metric.font(small ? "2xs" : "sm", weight: .semibold))
                            .foregroundStyle(state == .met ? Palette.success : state == .under ? Palette.warning : Palette.textMuted)
                            .accessibilityLabel("Planned \(Prescription.format(planned, precision: MetricValues.precision(metric)))\(state == .met ? ", met" : state == .under ? ", under plan" : "")")
                    }
                }
            }
        }
    }

    private func singleMetricRow(_ metric: JSONValue, split: String?, label: String) -> some View {
        let id = metric["id"]?.string ?? ""
        return metricRow(metric, split: split, value: MetricValues.value(instance["metrics"]?.array ?? [], metricId: id, splitId: split),
                         hint: ProgressHint.text(metricId: id, comparison: comparison, mode: deltaMode, completed: done)) { typed in
            run {
                try await model.singleMetric(instance, metric: metric, split: split, typed: typed)
                await model.loadProgress(for: self.id, force: true)
            }
        }
    }

    // MARK: Totals

    private var tracked: [JSONValue] { ProgressAggregations.tracked(metricDefinitions) }

    private var aggregate: ProgressAggregations.Result? {
        let sets = model.sets(instance)
        if !sets.isEmpty && !tracked.isEmpty { return ProgressAggregations.compute(sets: sets, definitions: tracked) }
        return comparison?["derived_summary"]?["auto_aggregations"].map(ProgressAggregations.Result.init(server:))
    }

    private var setYields: [Int: Double] {
        guard ProgressAggregations.canComputeYield(tracked) else { return [:] }
        return Dictionary((aggregate?.yieldPerSet ?? []).map { ($0.index, $0.yield) }, uniquingKeysWith: { first, _ in first })
    }

    private var previousYields: [Int: Double] {
        let rows = comparison?["derived_summary"]?["prev_auto_aggregations"]?["yield_per_set"]?.array ?? []
        return Dictionary(rows.compactMap { row in
            row["set_index"]?.number.flatMap { index in row["yield"]?.number.map { (Int(index), $0) } }
        }, uniquingKeysWith: { first, _ in first })
    }

    /// buildActivitySummaryMetrics: each additive total, the total yield, then the best set.
    @ViewBuilder private var summary: some View {
        if let aggregate {
            let rows = summaryRows(aggregate)
            if !rows.isEmpty {
                FlowLayout(spacing: SessionCardWeb.none, lineSpacing: Metric.spacing("xs")) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        HStack(spacing: SessionCardWeb.metaGap) {
                            if index > 0 { Text("·").foregroundStyle(Palette.textMuted).padding(.horizontal, SessionCardWeb.metaGap) }
                            Text(row.label).foregroundStyle(Palette.textMuted)
                            HStack(spacing: SessionCardWeb.none) {
                                Text(row.value).fontWeight(row.muted ? .regular : .semibold)
                                    .foregroundStyle(row.muted ? AnyShapeStyle(Palette.textMuted) : AnyShapeStyle(Palette.textPrimary))
                                if let delta = row.delta {
                                    Text(" \(delta.label)").font(Metric.font("2xs", weight: .semibold))
                                        .foregroundStyle(delta.improved ? Palette.success : Palette.danger)
                                }
                            }
                        }
                        .font(Metric.font("xs")).lineHeight(12, 18.6)
                    }
                }
                .padding(.top, Metric.spacing("sm"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: SessionCardWeb.hairline) }
            }
        }
    }

    private func summaryRows(_ aggregate: ProgressAggregations.Result) -> [(label: String, value: String, delta: (label: String, improved: Bool)?, muted: Bool)] {
        let hasYield = ProgressAggregations.canComputeYield(tracked) && aggregate.totalYield != nil
        var rows: [(label: String, value: String, delta: (label: String, improved: Bool)?, muted: Bool)] = []
        for metric in tracked where metric["is_additive"]?.bool != false {
            guard let id = metric["id"]?.string, let total = aggregate.additiveTotals[id] else { continue }
            rows.append(("Total \(metric["name"]?.string ?? ""):", "\(ProgressAggregations.format(total)) \(metric["unit"]?.string ?? "")", nil, false))
        }
        if hasYield, let total = aggregate.totalYield {
            let previous = comparison?["metric_comparisons"]?.array?.first { $0["type"]?.string == "yield" }?["previous_value"]?.number
            let delta = comparison?["is_first_instance"]?.bool == true ? nil
                : previous.flatMap { ProgressHint.total(current: total, previous: $0, mode: deltaMode) }
            rows.append(("Total yield:", ProgressAggregations.format(total), delta, false))
        }
        if let best = aggregate.bestSetIndex {
            let value = hasYield && aggregate.bestSetYield != nil
                ? "= \(ProgressAggregations.format(aggregate.bestSetYield!))"
                : tracked.compactMap { metric -> String? in
                    guard let id = metric["id"]?.string, let found = aggregate.bestSetValues[id] else { return nil }
                    return "\(ProgressAggregations.format(found)) \(metric["unit"]?.string ?? "")"
                }.joined(separator: " × ")
            if !value.isEmpty { rows.append(("Best:", "Set \(best + 1) \(value)", nil, true)) }
        }
        return rows
    }
}

/// The × the web's CloseIcon draws.
struct CloseGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = rect.width / 24
        var path = Path()
        path.move(to: CGPoint(x: 6 * scale, y: 6 * scale))
        path.addLine(to: CGPoint(x: 18 * scale, y: 18 * scale))
        path.move(to: CGPoint(x: 18 * scale, y: 6 * scale))
        path.addLine(to: CGPoint(x: 6 * scale, y: 18 * scale))
        return path
    }
}

/// MetricValueEditor: the value at the metric's precision, saved when the field is left or Return is
/// pressed; "+−" opens the operator keys a phone's keypad lacks, for "2.5*4".
struct MetricField: View {
    let definition: JSONValue
    let value: JSONValue?
    let commit: (String) -> Void
    let focus: () -> Void
    @State private var draft = ""
    @State private var showKeys = false
    @FocusState private var focused: Bool

    private var shown: String { MetricValues.inputText(definition, value) }

    private var predefinedValues: [String] {
        let raw = definition["predefined_values"]?.array ?? definition["options"]?.array ?? []
        return raw.compactMap { item in
            if let s = item.string, !s.isEmpty { return s }
            if let n = item.number { return ProgressAggregations.format(n) }
            if let label = item["label"]?.string ?? item["value"]?.string { return label }
            return nil
        }
    }

    var body: some View {
        let options = predefinedValues
        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            if !options.isEmpty {
                // MetricValueEditor's predefined values: the shared Select, with an empty choice that clears it.
                FGSelect(label: nil, options: [("", "Select…")] + options.map { ($0, $0) },
                         selection: Binding(get: { draft }, set: { value in
                             focus()
                             draft = value
                             commit(value)
                         }), size: .sm)
                    .frame(width: SessionCardWeb.selectWidth)
                    .accessibilityLabel(definition["name"]?.string ?? "Metric")
            } else {
                HStack(spacing: Metric.spacing("xs")) {
                    TextField("", text: $draft)
                        .inputFont(13)
                        .focused($focused)
                        .metricKeyboard(duration: definition["input_type"]?.string == "duration", text: draft)
                        // .metricInput at phone width: the value column's width; the success colour while focused.
                        .padding(.horizontal, SessionCardWeb.inputPadH).frame(maxWidth: .infinity).frame(height: SessionCardWeb.metricFieldHeight)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(focused ? Palette.success : Palette.border, lineWidth: SessionCardWeb.hairline))
                        .onSubmit { focused = false }
                        .accessibilityLabel(definition["name"]?.string ?? "Metric")
                    if definition["input_type"]?.string != "duration" {
                        Button { showKeys.toggle(); focused = true } label: {
                            FGText("+−", tone: .secondary)
                                .frame(width: SessionCardWeb.mathToggleWidth, height: SessionCardWeb.metricFieldHeight)
                                .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: SessionCardWeb.hairline))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(showKeys ? "Hide math keys" : "Show math keys")
                    }
                }
            }
            if showKeys {
                HStack(spacing: Metric.spacing("xs")) {
                    ForEach(["+", "−", "×", "÷", "(", ")"], id: \.self) { key in
                        Button { draft.append(key) } label: {
                            Text(key).font(Metric.font("base")).foregroundStyle(Palette.textPrimary)
                                .frame(width: SessionCardWeb.mathKeyWidth, height: SessionCardWeb.mathKeyHeight)
                                .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: SessionCardWeb.hairline))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .onAppear { draft = shown }
        .onChange(of: shown) { _, next in if !focused { draft = next } }
        .onChange(of: focused) { _, now in
            if now { focus(); return }
            showKeys = false
            guard draft != shown else { return }
            let typed = draft
            if let stored = MetricValues.storage(definition, typed) { draft = MetricValues.inputText(definition, .string(stored)) }
            commit(typed)
        }
    }
}

extension View {
    /// A number field's keyboard: the number pad, and (given the field's text) MathKeyBar's + − × ÷ ( ) and
    /// "= result" in the bar over it, beside Done (keyboardDoneBar). A number pad has no operator keys.
    @ViewBuilder func metricKeyboard(duration: Bool, text: String? = nil) -> some View {
        #if os(iOS)
        if let text, !duration {
            keyboardType(.decimalPad)
                .toolbar { ToolbarItemGroup(placement: .keyboard) { MathKeys(text: text) } }
        } else {
            keyboardType(duration ? .numbersAndPunctuation : .decimalPad)
        }
        #else
        self
        #endif
    }
}

#if os(iOS)
/// MathKeyBar: the operator keys, typed at the caret of the field being edited, and "= result", which replaces
/// the field's text with what it works out to.
private struct MathKeys: View {
    let text: String
    private static let keys: [(text: String, label: String)] = [
        ("+", "Plus"), ("−", "Minus"), ("×", "Times"), ("÷", "Divide"), ("(", "Open bracket"), (")", "Close bracket"),
    ]

    var body: some View {
        let result = MetricValues.expressionResult(text)
        ForEach(Self.keys, id: \.text) { key in
            Button(key.text) { EditingField.insert(key.text) }
                .accessibilityLabel(key.label)
        }
        Button(result.map { "= \(MetricValues.formatResult($0))" } ?? "=") {
            if let result { EditingField.replace(with: MetricValues.formatResult(result)) }
        }
        .disabled(result == nil)
        .accessibilityLabel(result.map { "Equals \(MetricValues.formatResult($0))" } ?? "Equals")
    }
}

/// The text field being edited, found as the first responder.
@MainActor
enum EditingField {
    fileprivate static weak var found: UIResponder?

    private static func current() -> (UIResponder & UITextInput)? {
        found = nil
        UIApplication.shared.sendAction(#selector(UIResponder.fgReportFirstResponder), to: nil, from: nil, for: nil)
        return found as? (UIResponder & UITextInput)
    }

    static func insert(_ text: String) { current()?.insertText(text) }

    /// All of it replaced, as typing over a selection does, so the field's binding follows.
    static func replace(with text: String) {
        guard let field = current(), let all = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument) else { return }
        field.selectedTextRange = all
        field.insertText(text)
    }
}

extension UIResponder {
    @objc fileprivate func fgReportFirstResponder() { EditingField.found = self }
}
#endif

/// An activity's start or stop: "YYYY-MM-DD HH:MM:SS" in the user's time zone, saved when left; once
/// it's set and the card is chosen, "±" opens useRelativeTimeAdjustment's field ("+10m", "-1h30m",
/// "now", "now - 30m"). Either way a start can't pass its stop (validateTimerRange).
struct SessionTimeField: View {
    let label: String
    let value: String?
    let counterpart: String?
    let timeZone: TimeZone
    let enabled: Bool
    var adjustable = false
    let save: (Date?) -> Void
    @State private var draft = ""
    @State private var error: String?
    @State private var adjusting = false
    @FocusState private var focused: Bool

    private var formatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }

    private var current: Date? { value.flatMap(SessionCardContent.parseDate) }
    private var shown: String { current.map(formatter.string(from:)) ?? "" }
    private var isStart: Bool { label == "Start" }

    /// validateTimerRange.
    private func rangeError(_ date: Date) -> String? {
        guard let other = counterpart.flatMap(SessionCardContent.parseDate) else { return nil }
        if isStart && date > other { return "Start must be before stop" }
        if !isStart && date < other { return "Stop must be after start" }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
            HStack(spacing: SessionCardWeb.metaGap) {
                Text(label.uppercased()).font(Metric.font(size: SessionCardWeb.fieldLabelSize)).foregroundStyle(Palette.textMuted).lineHeight(9, 10.8)
                if adjustable && current != nil {
                    // useRelativeTimeAdjustment: the panel under the ± itself, at its left edge.
                    TimeAdjustmentToggle(target: isStart ? "start" : "stop", open: $adjusting)
                        .timeAdjustment(isPresented: $adjusting, target: isStart ? "start" : "stop", current: current,
                                        validate: rangeError, apply: { save($0) })
                }
            }
            .frame(height: SessionCardWeb.adjustRowHeight, alignment: .leading)
            TextField("YYYY-MM-DD HH:MM:SS", text: $draft)
                .font(.system(size: SessionCardWeb.timeFieldFontSize, design: .monospaced))
                .focused($focused)
                .disabled(!enabled)
                .padding(.horizontal, SessionCardWeb.inputPadH).frame(height: SessionCardWeb.fieldHeight)
                .background(enabled ? AnyShapeStyle(Palette.input) : AnyShapeStyle(Palette.cardAlt), in: RoundedRectangle(cornerRadius: SessionCardWeb.tightRadius))
                .overlay(RoundedRectangle(cornerRadius: SessionCardWeb.tightRadius).strokeBorder(error == nil ? Palette.border : Palette.danger, lineWidth: SessionCardWeb.hairline))
                .onSubmit { focused = false }
                .accessibilityLabel("Activity \(label.lowercased()) time")
            if let error { Text(error).font(Metric.font("2xs")).foregroundStyle(Palette.danger) }
        }
        .onAppear { draft = shown }
        .onChange(of: shown) { _, next in if !focused { draft = next } }
        .onChange(of: focused) { _, now in
            guard !now, draft != shown else { return }
            let trimmed = draft.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { error = nil; save(nil); return }
            guard let date = formatter.date(from: trimmed) else { error = "Use YYYY-MM-DD HH:MM:SS"; return }
            if let range = rangeError(date) { error = range; return }
            error = nil
            save(date)
        }
    }
}

/// The activity's notes: those carried in from earlier sessions first, then its own (newest first),
/// then NoteQuickAdd with attachments.
struct SessionActivityNotes: View {
    let model: SessionDetailModel
    let instance: JSONValue
    let run: (@escaping () async throws -> Void) -> Void

    var body: some View {
        let id = instance["id"]?.string ?? ""
        let setIndex = model.selectedInstanceId == id ? model.selectedSetIndex : nil
        let carried = SessionDetailModel.carried(model.carriedNotes, instance: instance)
        let own = model.notes(for: id)
        VStack(alignment: .leading, spacing: .zero) {
            // .notesTimelineContainer: NoteTimeline (6pt apart), 10 above the composer.
            if !carried.isEmpty || !own.isEmpty {
                VStack(alignment: .leading, spacing: SidePaneWeb.noteGap) {
                    ForEach(carried, id: \.self) { note in SessionNoteRow(model: model, note: note, carried: true, run: run) }
                    ForEach(own, id: \.self) { note in SessionNoteRow(model: model, note: note, run: run) }
                }
                .padding(.horizontal, Metric.spacing("sm"))
                .padding(.bottom, SessionCardWeb.notesBottomGap)
            }
            SessionNoteComposer(model: model, placeholder: setIndex.map { "Note for Set #\($0 + 1)..." } ?? "Add a note about this activity...",
                                edge: true) {
                content, attachments in
                let set = model.selectedInstanceId == id ? model.selectedSetIndex : nil
                run { try await model.addNote(content, instance: instance, setIndex: set, attachments: attachments) }
            }
        }
    }
}


/// .metricInputContainer's grid at phone width: [name 1fr] [value 1.2fr, at least `valueMin`] [unit, fixed]. A fixed
/// unit column keeps the values of every row and set in line.
struct MetricRowLayout: Layout {
    let gap: CGFloat
    let unit: CGFloat
    let valueMin: CGFloat
    let valueShare: CGFloat

    private func widths(_ total: CGFloat) -> (label: CGFloat, value: CGFloat) {
        let free = max(0, total - unit - 2 * gap)
        let value = max(valueMin, free * valueShare / (1 + valueShare))
        return (max(0, free - value), value)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.width ?? 320
        let (label, value) = widths(total)
        let columns = [label, value, unit]
        let height = zip(subviews, columns).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        return CGSize(width: total, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (label, value) = widths(bounds.width)
        var x = bounds.minX
        for (subview, width) in zip(subviews, [label, value, unit]) {
            let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            subview.place(at: CGPoint(x: x, y: bounds.midY - size.height / 2), proposal: ProposedViewSize(width: width, height: size.height))
            x += width + gap
        }
    }
}

/// Ends editing wherever it is (the field's keyboard goes).
@MainActor
func dismissKeyboard() {
    #if canImport(UIKit)
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    #endif
}
