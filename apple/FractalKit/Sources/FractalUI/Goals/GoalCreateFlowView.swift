import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// GoalDetailModal.module.css's create stepper & flow constants (cited to web CSS for native literal budget).
private enum CreateFlowWeb {
    static let stepperGap: CGFloat = 4 // web: client/src/components/GoalDetailModal.module.css .createStepper
    static let stepperPad: CGFloat = 3 // web: client/src/components/GoalDetailModal.module.css .createStepper
    static let stepDotSize: CGFloat = 18 // web: client/src/components/GoalDetailModal.module.css .createStepDot
    static let stepItemGap: CGFloat = 3 // web: client/src/components/GoalDetailModal.module.css .createStepItem
    static let stepItemPadY: CGFloat = 5 // web: client/src/components/GoalDetailModal.module.css .createStepItem
    static let levelIconSize: CGFloat = 15 // web: client/src/components/goals/GoalCreateFlow.jsx
    static let levelTabMinHeight: CGFloat = 36 // web: client/src/components/GoalDetailModal.module.css .createLevelTabs
    static let doneDotOpacity: Double = 0.22 // web: client/src/components/GoalDetailModal.module.css .createStepItemDone
    static let idleDotOpacity: Double = 0.55 // web: client/src/components/GoalDetailModal.module.css .createStepDot
}

/// @web goals/GoalCreateStepper
/// The four steps in the header: Details, Activities, Completion, Sequence. A step with a problem is marked.
struct GoalCreateStepper: View {
    let flow: GoalCreateModel
    let accentColor: String

    private static let labels = ["Details", "Activities", "Completion", "Sequence"]

    var body: some View {
        HStack(spacing: CreateFlowWeb.stepperGap) {
            ForEach(GoalCreateModel.Step.allCases, id: \.self) { stepButton($0) }
        }
        .padding(CreateFlowWeb.stepperPad)
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: SidePaneWeb.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Goal creation steps")
    }

    private func stepButton(_ step: GoalCreateModel.Step) -> some View {
        let active = step == flow.step, visited = step.rawValue < flow.step.rawValue
        let failed = flow.hasError(step), chosen = flow.hasContent(step) && !active
        let accent = Color(hex: accentColor)
        let fill: AnyShapeStyle = failed ? AnyShapeStyle(Palette.danger)
            : active ? AnyShapeStyle(accent)
            : visited ? AnyShapeStyle(accent.opacity(CreateFlowWeb.doneDotOpacity))
            : AnyShapeStyle(Palette.border.opacity(CreateFlowWeb.idleDotOpacity))
        let ink: AnyShapeStyle = failed ? AnyShapeStyle(ThemeColor("color-text-inverse"))
            : active ? AnyShapeStyle(Color(hex: ThemeColors.textColor(on: accentColor)))
            : visited ? AnyShapeStyle(Palette.textPrimary) : AnyShapeStyle(Palette.textSecondary)
        let label = Self.labels[step.rawValue]
        return Button { flow.go(to: step) } label: {
            VStack(spacing: CreateFlowWeb.stepItemGap) {
                Text(failed ? "!" : chosen ? "✓" : "\(step.rawValue + 1)")
                    .font(Metric.font("2xs", weight: .bold)).monospacedDigit()
                    .frame(width: CreateFlowWeb.stepDotSize, height: CreateFlowWeb.stepDotSize)
                    .foregroundStyle(ink)
                    .background(fill, in: Circle())
                Text(label)
                    .font(Metric.font("2xs", weight: .semibold))
                    .foregroundStyle(failed ? AnyShapeStyle(Palette.danger) : AnyShapeStyle(active ? Palette.textPrimary : visited ? Palette.textSecondary : Palette.textMuted))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, CreateFlowWeb.stepItemPadY)
            .padding(.horizontal, Metric.spacing("xs"))
            .background(active ? AnyShapeStyle(ThemeColor("color-bg-surface")) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
                .strokeBorder(active ? AnyShapeStyle(Palette.border) : AnyShapeStyle(.clear), lineWidth: SidePaneWeb.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(failed ? "\(label), needs attention" : label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// .createErrorBanner: what's wrong, on a danger-tinted card, with a way to act on it when there is one.
struct CreateErrorBanner<Action: View>: View {
    let messages: [String]
    @ViewBuilder let action: Action

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            ForEach(messages, id: \.self) { FGText($0, size: .sm).multilineTextAlignment(.leading) }
            action
        }
        .padding(.vertical, Metric.spacing("sm")).padding(.horizontal, Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ColorMix("color-brand-danger", 9, "transparent"), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
            .strokeBorder(ColorMix("color-brand-danger", 55, "color-border"), lineWidth: SidePaneWeb.hairline))
        .accessibilityElement(children: .contain)
    }
}

/// @web goals/GoalCreateFlow
/// The open step of the create form: details and level, activities, completion, or sequence and what comes after.
struct GoalCreateFlowView: View {
    @Bindable var flow: GoalCreateModel
    let accentColor: String
    /// What's ticked in the Activities step, which the panel's footer adds.
    @Binding var selection: ActivityPickerSelection
    let run: (@escaping () async throws -> Void) -> Void

    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: String?

    private var model: GoalDetailModel { flow.parent }
    private var dark: Bool { scheme == .dark }

    var body: some View {
        let messages = flow.bannerMessages
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            if !messages.isEmpty { CreateErrorBanner(messages: messages) { EmptyView() } }
            switch flow.step {
            case .details: detailsStep
            case .activities: activitiesStep
            case .completion: completionStep
            case .sequence: sequenceStep
            }
        }
        .task { await flow.links.loadParentScope(parentId: model.goalId, in: model) }
        .onChange(of: flow.focusRequest, initial: true) { _, request in
            guard let request else { return }
            focused = request.field
            // VoiceOver hears what was wrong wherever it was.
            AccessibilityNotification.Announcement(flow.errors[request.field] ?? "").post()
        }
    }

    private func label(_ text: String, required: Bool = false) -> some View {
        HStack(spacing: Metric.spacing("2xs")) {
            FGText(text, size: .xs, weight: .bold)
            if required { Text("*").font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.danger) }
        }
        // The field under it carries the name.
        .accessibilityHidden(true)
    }

    private func field<Content: View>(_ title: String, required: Bool = false, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            label(title, required: required)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Details

    private var detailsStep: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            field("Name", required: true) {
                FGTextField("Name", text: $flow.values.name, placeholder: "What do you want to achieve?", error: flow.errors["name"],
                            labelHidden: true)
                    .focused($focused, equals: "name")
            }
            if model.childTypes.count > 1 {
                field("Goal level") {
                    levelToggle
                    if let note = flow.levelNote { FGText(note, size: .xs, tone: .secondary) }
                }
            }
            field("Description", required: flow.descriptionRequired) {
                FGTextField("Description", text: $flow.values.description, placeholder: "Write your goal's description here.",
                            error: flow.errors["description"], axis: .vertical, rows: 3, labelHidden: true)
                    .focused($focused, equals: "description")
            }
            HStack(alignment: .top, spacing: Metric.spacing("lg")) {
                field("Start date") {
                    FGDateField(day: $flow.values.startedAt, latest: flow.values.deadline, spokenLabel: "Start date")
                    fieldError("started_at")
                }
                field("Deadline") {
                    FGDateField(day: $flow.values.deadline, earliest: flow.values.startedAt, spokenLabel: "Deadline")
                    fieldError("deadline")
                }
            }
            FGText("Activity before the start date and after the deadline doesn’t count toward completion.", size: .xs, tone: .muted)
                .padding(.top, -Metric.spacing("sm"))
            let warnings = model.deadlineWarnings(flow.values, creatingType: flow.type)
            if !warnings.isEmpty {
                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                    ForEach(warnings, id: \.self) { Text("•  \($0)") }
                }
                .font(Metric.font("xs")).foregroundStyle(Palette.textPrimary)
                .padding(.vertical, Metric.spacing("xs")).padding(.horizontal, Metric.spacing("sm"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ThemeColor("color-brand-warning-soft"), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
                    .strokeBorder(ColorMix("color-brand-warning", 55, "color-border"), lineWidth: SidePaneWeb.hairline))
            }
        }
    }

    @ViewBuilder private func fieldError(_ name: String) -> some View {
        if let message = flow.errors[name] {
            Text(message).font(Metric.font("xs")).foregroundStyle(Palette.danger).accessibilityLabel("Error: \(message)")
        }
    }

    private var levelToggle: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: Metric.spacing("xs")), count: 2)
        return LazyVGrid(columns: columns, spacing: Metric.spacing("xs")) {
            ForEach(model.childTypes, id: \.self) { type in
                let selected = flow.type == type
                let stub: JSONValue = ["type": .string(type)]
                let color = model.levels.color(for: stub, dark: dark)
                let word = typeDisplayName(type).replacing(" Goal", with: "")
                Button { flow.changeLevel(to: type) } label: {
                    HStack(spacing: Metric.spacing("xs")) {
                        GoalIcon(shape: model.levels.icon(for: stub), color: Color(hex: color),
                                 secondaryColor: Color(hex: model.levels.secondaryColor(for: stub, dark: dark)),
                                 isSmart: false, size: CreateFlowWeb.levelIconSize)
                        Text(word)
                            .font(Metric.font("xs", weight: .semibold))
                            .foregroundStyle(selected ? Palette.textPrimary : Palette.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: CreateFlowWeb.levelTabMinHeight)
                    .padding(.horizontal, Metric.spacing("sm"))
                    .background(selected ? AnyShapeStyle(Palette.card) : AnyShapeStyle(.clear),
                                in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(typeDisplayName(type))
                .accessibilityAddTraits(selected ? [.isToggle, .isSelected] : .isToggle)
            }
        }
        .padding(Metric.spacing("2xs"))
        .background(ThemeColor("color-toggle-track"), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md"))
            .strokeBorder(ThemeColor("color-toggle-track-border"), lineWidth: SidePaneWeb.hairline))
    }

    // MARK: Activities

    private var activitiesStep: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            GoalActivitiesPicker(model: flow.links, goalModel: model, selection: $selection, minimized: $flow.pickerMinimized, run: run)
            GoalActivitiesView(model: flow.links, goalModel: model, color: accentColor, run: run)
        }
    }

    // MARK: Completion

    private var completionStep: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            FGText("How does this goal complete?", size: .xs, weight: .bold)
            CompletionConditionEditor(values: $flow.values, model: model, creatingType: flow.type, errors: flow.conditionErrors,
                                      eligibleActivityIds: flow.eligibleActivityIds, onJumpToActivities: { flow.go(to: .activities) })
        }
    }

    // MARK: Sequence, and what comes after

    private var sequenceStep: some View {
        let options: [(value: GoalCreateModel.NextAction, label: String)] =
            [(.done, "Finish"), (.sibling, "Add next sibling")] + (flow.canHaveChildren ? [(.child, "Add child goal")] : [])
        return VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            GoalCreateSequenceView(flow: flow, accentColor: accentColor)
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                FGText("After creating this goal", size: .xs, weight: .bold)
                FGToggleTabs(items: options, selection: $flow.nextAction, radio: true)
                FGText(flow.nextAction == .sibling ? "Creates this goal and immediately starts another sibling under the same parent."
                       : flow.nextAction == .child ? "Creates this goal, focuses it in the tree, and immediately starts a child goal beneath it."
                       : "Creates this goal and returns to the parent goal details.", size: .xs, tone: .secondary)
            }
            .padding(.top, Metric.spacing("md"))
            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: SidePaneWeb.hairline) }
        }
    }
}

/// @web goals/GoalCreateSequenceSection
/// Where the new goal goes among its same-level siblings: started with them, or in a sequence they have.
struct GoalCreateSequenceView: View {
    let flow: GoalCreateModel
    let accentColor: String

    var body: some View {
        let levels = flow.parent.levels
        let steps = flow.sequenceSteps, siblings = flow.siblings
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack(spacing: Metric.spacing("sm")) {
                FGText("Sequence", size: .xs, weight: .bold).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if flow.sequence?.trackId != nil {
                    Button("Leave sequence") { flow.leaveSequence(); Haptics.remove() }.buttonStyle(.fg(.secondary, size: .sm))
                }
            }
            FGText("Each goal begins when the one before it completes. Later goals wait, paused, until then.", size: .xs, tone: .secondary)
            if siblings.isEmpty {
                FGText("No sibling goals at this level to sequence with.", size: .xs, tone: .secondary)
                    .padding(Metric.spacing("md"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ThemeColor("color-bg-hover"), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("md"))
                        .strokeBorder(Palette.border, style: StrokeStyle(lineWidth: SidePaneWeb.hairline, dash: SequenceWeb.dash)))
            } else {
                VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                    VStack(spacing: SequenceWeb.rowGap) {
                        ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                            row(step, index: index, steps: steps, levels: levels)
                        }
                    }
                    if !flow.unsequencedSiblings.isEmpty {
                        VStack(alignment: .leading, spacing: SequenceWeb.rowGap) {
                            FGText("Add a sibling at the same level:", size: .xs, tone: .secondary)
                            ForEach(flow.unsequencedSiblings, id: \.self) { goal in
                                SequenceAddCard(goal: goal, levels: levels) { flow.addToSequence(goal) }
                            }
                        }
                    }
                    ForEach(flow.joinableTracks, id: \.id) { track in joinable(track.id, members: track.members, levels: levels) }
                }
            }
        }
    }

    private func row(_ step: GoalCreateRules.SequenceStep, index: Int, steps: [GoalCreateRules.SequenceStep], levels: GoalLevels) -> some View {
        let goal = step.isDraft ? ["type": .string(flow.type)] : flow.parent.goals[step.id]
        let typed = flow.values.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = step.isDraft ? (typed.isEmpty ? "New Goal" : typed) : goal?["name"]?.string ?? "Goal"
        return SequenceStepRow(index: index, count: steps.count, id: step.id, name: name,
                               status: GoalCreateRules.status(of: step.id, in: steps), done: step.completed, current: step.isDraft,
                               accent: accentColor,
                               icon: SequenceGoalIcon(goal: goal, levels: levels, isSmart: step.isDraft ? flow.smart.allSatisfy { $0 } : nil),
                               removable: !step.isDraft,
                               move: { flow.moveInSequence(from: $0, to: $1) },
                               indexOf: { id in steps.firstIndex { $0.id == id } },
                               remove: { flow.removeFromSequence(step.id) })
    }

    /// A sequence the siblings already have, with "+ Join sequence".
    private func joinable(_ id: String, members: [JSONValue], levels: GoalLevels) -> some View {
        let steps = members.map { GoalCreateRules.SequenceStep(id: $0["id"]?.string ?? "", completed: $0["completed"]?.bool ?? false) }
        return VStack(alignment: .leading, spacing: SequenceWeb.rowGap) {
            HStack(spacing: Metric.spacing("sm")) {
                FGText("Existing sequence (\(members.count) \(members.count == 1 ? "goal" : "goals")):", size: .xs, tone: .secondary)
                Spacer(minLength: 0)
                Button("+ Join sequence") { flow.join(track: id); Haptics.add() }.buttonStyle(.fg(.secondary, size: .sm))
            }
            ForEach(Array(members.enumerated()), id: \.element) { index, goal in
                SequenceStepRow(index: index, id: steps[index].id, name: goal["name"]?.string ?? "Goal",
                                status: GoalCreateRules.status(of: steps[index].id, in: steps), done: steps[index].completed,
                                accent: accentColor, icon: SequenceGoalIcon(goal: goal, levels: levels))
            }
        }
    }
}
