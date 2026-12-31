import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// The segmented tabs used across forms and panes: now FGToggleTabs, the measured ViewToggleTabs.
/// `compact` hugs its labels instead of filling the row.
struct ToggleTabs: View {
    let items: [(value: String, label: String)]
    @Binding var value: String
    var compact = false
    var size: FGToggleTabs<String>.Size = .fill
    var radio = false

    var body: some View {
        FGToggleTabs(items: items, selection: $value, size: compact ? .compact : size, radio: radio)
            .fixedSize(horizontal: compact, vertical: false)
    }
}

/// GoalEditForm.jsx: name, description, review cadence, start and due dates with their guidance, and
/// how the goal completes. Edits a goal, or creates a child of it (`creating` names the child's level).
struct GoalFormView: View {
    let model: GoalDetailModel
    let creating: String?
    @Binding var values: GoalFormValues
    @Binding var errors: [String: String]

    private enum Web {
        static let attachIconSize: CGFloat = 16 // web: client/src/components/notes/AttachableField.jsx
        static let attachButtonSize: CGFloat = 38 // web: client/src/components/notes/MediaAttachment.module.css .attachButton
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            field("Name") {
                TextField("", text: $values.name).inputFont(15).inputBox(height: 40)
                    .accessibilityLabel("Name")
                if let error = errors["name"] { errorText(error) }
            }
            field("Description") {
                HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                    FGTextField("Description", text: $values.description,
                                placeholder: "Write your goal's description here. Optionally attach pictures, video or audio with the paperclip, or paste or drop them in.",
                                axis: .vertical, rows: 3, size: .bare)
                    Button {} label: {
                        Image(systemName: "paperclip")
                            .font(.system(size: Web.attachIconSize, weight: .medium))
                            // AttachMenuButton.module.css .button: the paperclip in the brand colour.
                            .foregroundStyle(Palette.brand)
                            .frame(width: Web.attachButtonSize, height: Web.attachButtonSize)
                            .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Attach pictures, video or audio")
                }
            }
            .padding(.top, Metric.spacing("sm"))
            if creating == nil, model.usesReviews {
                field("Review (SMART)") {
                    ReviewCadenceEditor(values: $values, levelCadence: model.levelCadence, next: model.nextReviewLine(values))
                }
            }
            HStack(alignment: .top, spacing: Metric.spacing("lg")) {
                field("Start date") { FGDateField(day: $values.startedAt, latest: values.deadline).accessibilityLabel("Start date") }
                field("Deadline") { FGDateField(day: $values.deadline, earliest: values.startedAt).accessibilityLabel("Deadline") }
            }
            Text("Activity before the start date and after the deadline doesn’t count toward completion.")
                .font(Metric.font("xs")).foregroundStyle(Palette.textMuted).padding(.top, -8)
            let warnings = model.deadlineWarnings(values, creatingType: creating)
            if !warnings.isEmpty {
                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                    ForEach(warnings, id: \.self) { Text("•  \($0)") }
                }
                .font(Metric.font("xs")).foregroundStyle(Palette.textPrimary)
                .padding(.vertical, 6).padding(.horizontal, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ThemeColor("color-brand-warning-soft"), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(ColorMix("color-brand-warning", 55, "color-border"), lineWidth: 1))
            }
            field("How does this goal complete?") {
                CompletionConditionEditor(values: $values, model: model, creatingType: creating, errors: errors)
            }
            .padding(.top, Metric.spacing("xs"))
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            Text(label).font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textPrimary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func errorText(_ text: String) -> some View {
        Text(text).font(Metric.font("xs")).foregroundStyle(Palette.danger)
    }
}

/// GoalReviewCadence.jsx: "Review this goal", then every N days/weeks/months/years ("level default"
/// while it follows the level's).
struct ReviewCadenceEditor: View {
    @Binding var values: GoalFormValues
    let levelCadence: GoalReview.Cadence?
    /// When the next review falls under the cadence shown (GoalDetailModel.nextReviewLine).
    var next: String?

    var body: some View {
        let shown = values.reviewCadence ?? levelCadence ?? GoalReview.Cadence(value: 1, unit: "months")
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            Toggle(isOn: $values.reviewsOn) { FGText("Review this goal", size: .sm) }
                .toggleStyle(.fgCheckbox)
            if values.reviewsOn {
                HStack(spacing: Metric.spacing("sm")) {
                    FGText("every", size: .sm, tone: .secondary)
                    // The web's number input and Select, not a system stepper and menu.
                    FGTextField(text: Binding(get: { String(shown.value) }, set: { text in
                        guard let value = Int(text.filter(\.isNumber)) else { return }
                        set(GoalReview.Cadence(value: max(1, min(value, 999)), unit: shown.unit))
                    }), size: .sm)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                        .frame(width: ReviewCadenceEditor.amountWidth)
                        .accessibilityLabel("Review cadence amount")
                    FGSelect(label: nil, options: GoalReview.cadenceUnits.map { ($0, $0) },
                             selection: Binding(get: { shown.unit }, set: { set(GoalReview.Cadence(value: shown.value, unit: $0)) }),
                             size: .sm)
                        .fixedSize()
                        .accessibilityLabel("Review cadence unit")
                    if values.reviewCadence == nil { FGText("(level default)", size: .xs, tone: .muted) }
                }
                if let next { FGText(next, size: .xs, tone: .muted) }
            }
        }
    }

    static let amountWidth: CGFloat = 56 // web: client/src/components/goalDetail/GoalReviewCadence.module.css .amount

    /// Picking the level's own cadence clears the goal's.
    private func set(_ cadence: GoalReview.Cadence) {
        values.reviewCadence = cadence == levelCadence ? nil : cadence
    }
}

/// CompletionConditionEditor.jsx: manual, every child, or an activity threshold with its kind, measure,
/// rules or total, required tags, and the sentence it reads as.
struct CompletionConditionEditor: View {
    @Binding var values: GoalFormValues
    let model: GoalDetailModel
    let creatingType: String?
    let errors: [String: String]
    var eligibleActivityIds: Set<String>? = nil
    var onJumpToActivities: (() -> Void)? = nil
    /// The goal's colour, around "← Associate activities".
    var accentColor: String? = nil

    static let hints = ["activity_threshold": "Completes on its own when your logged activity reaches the threshold.",
                        "children": "Completes on its own when every child goal is complete.",
                        "manual": "Completes when you mark it complete."]
    static let kindHints = ["single_session": "Reach it within one session.",
                            "cumulative": "Add up across every session in the goal’s active period.",
                            "consistency": "Repeat it a number of times in the goal’s active period."]

    var body: some View {
        let type = creatingType ?? model.type
        let viaChildren = ["UltimateGoal", "LongTermGoal", "MidTermGoal", "ShortTermGoal"].contains(type ?? "")
            || values.completionCondition == "children"
        let options = ["activity_threshold"] + (viaChildren ? ["children"] : []) + ["manual"]
        let allowedIds = eligibleActivityIds ?? model.associatedActivityIds
        let choices = model.activities.values.filter { activity in
            let id = activity["id"]?.string ?? ""
            return allowedIds.contains(id) || (eligibleActivityIds == nil && id == values.conditionDraft?.activityId)
        }.sorted { ($0["name"]?.string ?? "") < ($1["name"]?.string ?? "") }
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            FGToggleTabs(items: options.map { ($0, GoalCondition.completionLabels[$0] ?? $0) },
                         selection: Binding(get: { values.completionCondition }, set: { choose($0, choices: choices) }),
                         minTabHeight: ComponentSpecs.inputDefault.parts["field"]!.height)
            Text((Self.hints[values.completionCondition] ?? "") + (values.completionCondition != "manual" ? " You can always complete it yourself." : ""))
                .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            if values.completionCondition == "activity_threshold" {
                if choices.isEmpty {
                    // .emptyThresholdCard
                    VStack(spacing: Metric.spacing("sm")) {
                        FGText("No activities associated yet", size: .md, weight: .semibold)
                        FGText("Link at least one activity to this goal so you can configure an automatic completion threshold.", size: .sm, tone: .secondary)
                            .multilineTextAlignment(.center)
                        if let onJumpToActivities {
                            Button(action: onJumpToActivities) {
                                FGText("← Associate activities", size: .sm, weight: .semibold)
                                    .padding(.vertical, Metric.spacing("sm")).padding(.horizontal, Metric.spacing("md"))
                                    .background(ThemeColor("color-bg-surface"), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
                                        .strokeBorder(accentColor.map { AnyShapeStyle(Color(hex: $0)) } ?? AnyShapeStyle(Palette.brand), lineWidth: SidePaneWeb.hairline))
                                    .contentShape(Rectangle().inset(by: -Metric.spacing("xs")))
                            }
                            .buttonStyle(BareButtonStyle())
                            .padding(.top, Metric.spacing("xs"))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Metric.spacing("2xl")).padding(.horizontal, Metric.spacing("lg"))
                    .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("md"))
                        .strokeBorder(Palette.border, style: StrokeStyle(lineWidth: SidePaneWeb.hairline, dash: SequenceWeb.dash)))
                } else if let draft = values.conditionDraft {
                    threshold(draft, choices: choices)
                }
            }
        }
    }

    private func choose(_ condition: String, choices: [JSONValue]) {
        values.completionCondition = condition
        if condition == "activity_threshold", values.conditionDraft == nil {
            values.conditionDraft = GoalCondition.createDraft(choices.first)
        }
    }

    private var draft: Binding<GoalCondition.Draft> {
        Binding(get: { values.conditionDraft ?? GoalCondition.Draft() }, set: { values.conditionDraft = $0 })
    }

    @ViewBuilder private func threshold(_ current: GoalCondition.Draft, choices: [JSONValue]) -> some View {
        let activity = model.activities[current.activityId]
        let metrics = GoalCondition.activeMetrics(activity)
        let hasYield = !GoalCondition.yieldMetricIds(activity).isEmpty
        let sets = GoalCondition.usesSets(activity)
        let measures = (GoalCondition.kinds.first { $0.value == current.kind }?.measures ?? ["sets"])
            .filter { ($0 != "yield" || hasYield) && ($0 != "set_yield" || (hasYield && sets)) }
        let labels = ["sets": sets ? "Sets meeting rules" : "Meets metric rules", "metric": "A metric total",
                      "yield": "Total yield", "set_yield": "Yield per set"]
        VStack(alignment: .leading, spacing: 10) {
            labelled("Name") {
                TextField(model.name.isEmpty ? "Defaults to the goal’s name" : model.name, text: draft.name).inputFont(14).inputBox(height: 40)
            }
            labelled("Activity") {
                Picker("Activity", selection: Binding(get: { current.activityId }, set: { id in
                    values.conditionDraft = GoalCondition.changeActivity(current, to: model.activities[id])
                })) {
                    if activity == nil { Text("Choose an activity…").tag("") }
                    ForEach(choices, id: \.self) { Text($0["name"]?.string ?? "").tag($0["id"]?.string ?? "") }
                }
                .pickerStyle(.menu)
            }
            if activity != nil {
                ToggleTabs(items: GoalCondition.kinds.map { ($0.value, $0.label) },
                           value: Binding(get: { current.kind }, set: { kind in
                               values.conditionDraft = GoalCondition.changeKind(current, to: kind, activity: activity)
                           }))
                Text(Self.kindHints[current.kind] ?? "").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                if measures.count > 1 {
                    ForEach(measures, id: \.self) { measure in
                        Button {
                            var next = current
                            next.measure = measure
                            if measure == "sets", next.rules.isEmpty { next.rules = GoalCondition.createDraft(activity, kind: current.kind).rules }
                            values.conditionDraft = next
                        } label: {
                            HStack(spacing: Metric.spacing("sm")) {
                                Image(systemName: current.measure == measure ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(current.measure == measure ? Palette.brand : Palette.textMuted)
                                Text(labels[measure] ?? measure).font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let error = errors["measure"] { errorLine(error) }
                if current.measure == "sets" {
                    rules(current, activity: activity, metrics: metrics, sets: sets)
                } else {
                    total(current, metrics: metrics)
                }
                Text(GoalCondition.describe(previewCondition(current), activity: activity))
                    .font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.textPrimary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ColorMix(.hex(model.levels.color(for: model.goal ?? [:], dark: false)), 8, "color-bg-card"),
                                in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(Metric.spacing("md"))
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
    }

    /// The draft as a condition for its sentence, numbers as typed.
    private func previewCondition(_ current: GoalCondition.Draft) -> JSONValue {
        guard case .object(var fields) = GoalCondition.payload(current) else { return .null }
        fields["min_sets"] = .string(current.minSets)
        fields["required_count"] = .string(current.requiredCount)
        fields["target_value"] = .string(current.targetValue)
        fields["rules"] = .array(current.rules.map { ["metric_definition_id": .string($0.metricId), "operator": .string($0.op),
                                                      "value": .string($0.value)] })
        return .object(fields)
    }

    @ViewBuilder private func rules(_ current: GoalCondition.Draft, activity: JSONValue?, metrics: [JSONValue], sets: Bool) -> some View {
        let used = Set(current.rules.map(\.metricId))
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            FlowLayout(spacing: 6, lineSpacing: 6) {
                if current.kind == "single_session" && !sets {
                    Text("In one session, where")
                } else if current.kind == "single_session" {
                    Text("At least"); countField(draft.minSets, label: "Sets")
                    Text(current.minSets == "1" ? "set where" : "sets where")
                    aggregateToggle(current); Text("is")
                } else if current.kind == "consistency" {
                    countField(draft.requiredCount, label: "Times")
                    Text(current.rules.isEmpty ? "completed sessions" : sets ? "sessions with at least" : "sessions where")
                    if !current.rules.isEmpty, sets {
                        countField(draft.minSets, label: "Sets")
                        Text(current.minSets == "1" ? "set where" : "sets where")
                        aggregateToggle(current); Text("is")
                    }
                }
            }
            .font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
            if sets, !current.rules.isEmpty {
                Text(current.setAggregate == "average" ? "The average across every counted set must meet each rule."
                     : "Each of those sets must meet every rule.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            }
            if current.kind == "consistency" {
                Button { draft.consecutive.wrappedValue.toggle() } label: {
                    HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                        PickerCheck(checked: current.consecutive).scaleEffect(0.8).frame(width: 16, height: 16)
                        (Text("In a row").foregroundStyle(Palette.textPrimary)
                            + Text(!current.rules.isEmpty || !current.tagIds.isEmpty
                                   ? " — a logged session that misses resets the count"
                                   : " — every logged session counts, so this only matters with rules or tags").foregroundStyle(Palette.textMuted))
                            .font(Metric.font("sm")).multilineTextAlignment(.leading)
                    }
                }
                .buttonStyle(.plain)
                .disabled(current.requiredCount == "1" && !current.consecutive)
            }
            ForEach(["min_sets", "required_count", "rules"], id: \.self) { key in if let error = errors[key] { errorLine(error) } }
            ForEach(Array(current.rules.enumerated()), id: \.offset) { index, rule in
                ruleRow(index: index, rule: rule, metrics: metrics, used: used,
                        canRemove: current.kind == "consistency" || current.rules.count > 1)
                if let error = errors["rule-\(index)"] { errorLine(error) }
            }
            if let next = metrics.first(where: { !used.contains($0["id"]?.string ?? "") }) {
                Button("+ Add a metric rule") {
                    draft.rules.wrappedValue.append(.init(metricId: next["id"]?.string ?? "", op: GoalCondition.inferOperator(next), value: ""))
                    Haptics.add()
                }
                .font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.brand)
            }
            if metrics.isEmpty, current.kind != "consistency" {
                Text("\(activity?["name"]?.string ?? "This activity") tracks no metrics; use Consistency to count sessions.")
                    .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            }
        }
    }

    private func ruleRow(index: Int, rule: GoalCondition.Rule, metrics: [JSONValue], used: Set<String>, canRemove: Bool) -> some View {
        let metric = metrics.first { $0["id"]?.string == rule.metricId }
        let unit = GoalCondition.displayUnit(name: metric?["name"]?.string ?? "", unit: metric?["unit"]?.string ?? "")
        let binding = Binding(get: { draft.wrappedValue.rules[index] }, set: { draft.wrappedValue.rules[index] = $0 })
        return HStack(spacing: 6) {
            Picker("Metric", selection: Binding(get: { rule.metricId }, set: { id in
                binding.wrappedValue = .init(metricId: id, op: GoalCondition.inferOperator(metrics.first { $0["id"]?.string == id }), value: rule.value)
            })) {
                ForEach(metrics, id: \.self) { candidate in
                    let id = candidate["id"]?.string ?? ""
                    Text(candidate["name"]?.string ?? "").tag(id)
                }
            }
            .pickerStyle(.menu)
            Picker("Comparison", selection: binding.op) {
                ForEach(GoalCondition.ruleOperators, id: \.self) { Text(GoalCondition.symbols[$0] ?? $0).tag($0) }
            }
            .pickerStyle(.menu)
            TextField("", text: binding.value).inputFont(14).numberKeyboard().inputBox(height: 36).frame(maxWidth: 90)
            if !unit.isEmpty { Text(unit).font(Metric.font("xs")).foregroundStyle(Palette.textMuted) }
            if canRemove {
                Button { draft.wrappedValue.rules.remove(at: index); Haptics.remove() } label: { Text("×").font(Metric.font("xl")).foregroundStyle(Palette.textMuted) }
                    .buttonStyle(.plain).accessibilityLabel("Remove rule \(index + 1)")
            }
        }
    }

    @ViewBuilder private func total(_ current: GoalCondition.Draft, metrics: [JSONValue]) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            if current.measure == "set_yield" {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    Text("At least"); countField(draft.minSets, label: "Sets")
                    Text(current.minSets == "1" ? "set where" : "sets where"); aggregateToggle(current); Text("is")
                }
                .font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
            }
            HStack(spacing: 6) {
                if current.measure == "metric" {
                    Picker("Metric to total", selection: Binding(get: { current.metricId }, set: { id in
                        var next = current
                        next.metricId = id
                        next.op = GoalCondition.inferOperator(metrics.first { $0["id"]?.string == id })
                        values.conditionDraft = next
                    })) {
                        ForEach(metrics, id: \.self) { Text($0["name"]?.string ?? "").tag($0["id"]?.string ?? "") }
                    }
                    .pickerStyle(.menu)
                } else {
                    Text(current.measure == "set_yield" ? "Yield" : "Total yield").font(Metric.font("sm", weight: .semibold))
                }
                Picker("Total comparison", selection: draft.op) {
                    ForEach(GoalCondition.totalOperators, id: \.self) { Text(GoalCondition.symbols[$0] ?? $0).tag($0) }
                }
                .pickerStyle(.menu)
                TextField("", text: draft.targetValue).inputFont(14).numberKeyboard().inputBox(height: 36).frame(maxWidth: 110)
            }
            ForEach(["target_value", "metric", "min_sets"], id: \.self) { key in if let error = errors[key] { errorLine(error) } }
        }
    }

    private func countField(_ text: Binding<String>, label: String) -> some View {
        TextField("", text: text).inputFont(14).numberKeyboard().multilineTextAlignment(.center)
            .frame(width: 56).inputBox(height: 34).accessibilityLabel(label)
    }

    /// SetAggregateToggle: Best or Average.
    private func aggregateToggle(_ current: GoalCondition.Draft) -> some View {
        ToggleTabs(items: [("each", "Best"), ("average", "Average")], value: draft.setAggregate, compact: true)
    }

    private func labelled<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textSecondary)
            content()
        }
    }

    private func errorLine(_ text: String) -> some View {
        Text(text).font(Metric.font("xs")).foregroundStyle(Palette.danger)
    }
}
