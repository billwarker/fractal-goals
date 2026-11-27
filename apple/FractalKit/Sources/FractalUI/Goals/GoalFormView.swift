import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// components/common/ViewToggleTabs.jsx: options on a track, the chosen one raised.
struct ToggleTabs: View {
    let items: [(value: String, label: String)]
    @Binding var value: String
    var compact = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.value) { item in
                let active = value == item.value
                Button { value = item.value } label: {
                    Text(item.label).font(Metric.font(size: compact ? 12 : 13, weight: .semibold))
                        .foregroundStyle(active ? Palette.textPrimary : Palette.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, compact ? 14 : 8)
                        .padding(.vertical, 2)
                        .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? 28 : 32)
                        .background(active ? AnyShapeStyle(Palette.card) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 4))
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

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            field("Name") {
                TextField("", text: $values.name).inputFont(15).inputBox(height: 40)
                if let error = errors["name"] { errorText(error) }
            }
            field("Description") {
                TextField("Write your goal's description here.", text: $values.description, axis: .vertical)
                    .inputFont(14).lineLimit(3, reservesSpace: true).padding(.vertical, 8).inputBox()
            }
            if creating == nil, model.usesReviews {
                field("Review (SMART)") { ReviewCadenceEditor(values: $values, levelCadence: model.levelCadence) }
            }
            HStack(alignment: .top, spacing: 16) {
                field("Start date") { DateField(day: $values.startedAt, latest: values.deadline) }
                field("Deadline") { DateField(day: $values.deadline, earliest: values.startedAt) }
            }
            Text("Activity before the start date and after the deadline doesn’t count toward completion.")
                .font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted).padding(.top, -8)
            let warnings = model.deadlineWarnings(values, creatingType: creating)
            if !warnings.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(warnings, id: \.self) { Text("•  \($0)") }
                }
                .font(Metric.font(size: 12)).foregroundStyle(Palette.textPrimary)
                .padding(.vertical, 6).padding(.horizontal, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ThemeColor("color-brand-warning-soft"), in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(ColorMix("color-brand-warning", 55, "color-border"), lineWidth: 1))
            }
            field("How does this goal complete?") {
                CompletionConditionEditor(values: $values, model: model, creatingType: creating, errors: errors)
            }
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(Metric.font(size: 12, weight: .bold)).foregroundStyle(Palette.textPrimary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func errorText(_ text: String) -> some View {
        Text(text).font(Metric.font(size: 12)).foregroundStyle(Palette.danger)
    }
}

/// A date input as the web's: the day or empty, with a clear.
struct DateField: View {
    @Binding var day: String
    var earliest = ""
    var latest = ""

    var body: some View {
        HStack {
            if let date = CalendarHeatmapView.date(day) {
                DatePicker("", selection: Binding(get: { date }, set: { day = CalendarHeatmapView.format($0) }),
                           in: (CalendarHeatmapView.date(earliest) ?? .distantPast)...(CalendarHeatmapView.date(latest) ?? .distantFuture),
                           displayedComponents: .date)
                    .labelsHidden()
                    .environment(\.timeZone, TimeZone(identifier: "UTC")!)
                Spacer(minLength: 0)
                Button { day = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.textMuted) }
                    .buttonStyle(.plain).accessibilityLabel("Clear date")
            } else {
                Button("Set date") { day = CalendarHeatmapView.format(Date()) }
                    .font(Metric.font(size: 14)).foregroundStyle(Palette.textSecondary)
                Spacer(minLength: 0)
            }
        }
        .inputBox(height: 44)
    }
}

/// GoalReviewCadence.jsx: "Review this goal", then every N days/weeks/months/years ("level default"
/// while it follows the level's).
struct ReviewCadenceEditor: View {
    @Binding var values: GoalFormValues
    let levelCadence: GoalReview.Cadence?

    var body: some View {
        let shown = values.reviewCadence ?? levelCadence ?? GoalReview.Cadence(value: 1, unit: "months")
        VStack(alignment: .leading, spacing: 8) {
            Button { values.reviewsOn.toggle() } label: {
                HStack(spacing: 8) {
                    PickerCheck(checked: values.reviewsOn).scaleEffect(0.8).frame(width: 16, height: 16)
                    Text("Review this goal").font(Metric.font(size: 13)).foregroundStyle(Palette.textPrimary)
                }
            }
            .buttonStyle(.plain)
            if values.reviewsOn {
                HStack(spacing: 8) {
                    Text("every").font(Metric.font(size: 13)).foregroundStyle(Palette.textSecondary)
                    Stepper(value: Binding(get: { shown.value }, set: { set(GoalReview.Cadence(value: max(1, min($0, 999)), unit: shown.unit)) }),
                            in: 1...999) {
                        Text("\(shown.value)").font(Metric.font(size: 14)).monospacedDigit()
                    }
                    .fixedSize()
                    Picker("Unit", selection: Binding(get: { shown.unit }, set: { set(GoalReview.Cadence(value: shown.value, unit: $0)) })) {
                        ForEach(GoalReview.cadenceUnits, id: \.self) { Text($0) }
                    }
                    .labelsHidden()
                    if values.reviewCadence == nil {
                        Text("(level default)").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
                    }
                }
            }
        }
    }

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
        let choices = model.activities.values.filter { activity in
            model.associatedActivityIds.contains(activity["id"]?.string ?? "") || activity["id"]?.string == values.conditionDraft?.activityId
        }.sorted { ($0["name"]?.string ?? "") < ($1["name"]?.string ?? "") }
        VStack(alignment: .leading, spacing: 10) {
            ToggleTabs(items: options.map { ($0, GoalCondition.completionLabels[$0] ?? $0) },
                       value: Binding(get: { values.completionCondition }, set: { choose($0, choices: choices) }))
            Text((Self.hints[values.completionCondition] ?? "") + (values.completionCondition != "manual" ? " You can always complete it yourself." : ""))
                .font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
            if values.completionCondition == "activity_threshold" {
                if choices.isEmpty {
                    Text("Link an activity to this goal to complete it on a threshold.").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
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
                Text(Self.kindHints[current.kind] ?? "").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
                if measures.count > 1 {
                    ForEach(measures, id: \.self) { measure in
                        Button {
                            var next = current
                            next.measure = measure
                            if measure == "sets", next.rules.isEmpty { next.rules = GoalCondition.createDraft(activity, kind: current.kind).rules }
                            values.conditionDraft = next
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: current.measure == measure ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(current.measure == measure ? Palette.brand : Palette.textMuted)
                                Text(labels[measure] ?? measure).font(Metric.font(size: 13)).foregroundStyle(Palette.textPrimary)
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
                    .font(Metric.font(size: 13, weight: .medium)).foregroundStyle(Palette.textPrimary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ColorMix(.hex(model.levels.color(for: model.goal ?? [:], dark: false)), 8, "color-bg-card"),
                                in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(12)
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
        VStack(alignment: .leading, spacing: 8) {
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
            .font(Metric.font(size: 13)).foregroundStyle(Palette.textPrimary)
            if sets, !current.rules.isEmpty {
                Text(current.setAggregate == "average" ? "The average across every counted set must meet each rule."
                     : "Each of those sets must meet every rule.").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
            }
            if current.kind == "consistency" {
                Button { draft.consecutive.wrappedValue.toggle() } label: {
                    HStack(alignment: .top, spacing: 8) {
                        PickerCheck(checked: current.consecutive).scaleEffect(0.8).frame(width: 16, height: 16)
                        (Text("In a row").foregroundStyle(Palette.textPrimary)
                            + Text(!current.rules.isEmpty || !current.tagIds.isEmpty
                                   ? " — a logged session that misses resets the count"
                                   : " — every logged session counts, so this only matters with rules or tags").foregroundStyle(Palette.textMuted))
                            .font(Metric.font(size: 13)).multilineTextAlignment(.leading)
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
                }
                .font(Metric.font(size: 13, weight: .semibold)).foregroundStyle(Palette.brand)
            }
            if metrics.isEmpty, current.kind != "consistency" {
                Text("\(activity?["name"]?.string ?? "This activity") tracks no metrics; use Consistency to count sessions.")
                    .font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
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
            if !unit.isEmpty { Text(unit).font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted) }
            if canRemove {
                Button { draft.wrappedValue.rules.remove(at: index) } label: { Text("×").font(Metric.font(size: 18)).foregroundStyle(Palette.textMuted) }
                    .buttonStyle(.plain).accessibilityLabel("Remove rule \(index + 1)")
            }
        }
    }

    @ViewBuilder private func total(_ current: GoalCondition.Draft, metrics: [JSONValue]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if current.measure == "set_yield" {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    Text("At least"); countField(draft.minSets, label: "Sets")
                    Text(current.minSets == "1" ? "set where" : "sets where"); aggregateToggle(current); Text("is")
                }
                .font(Metric.font(size: 13)).foregroundStyle(Palette.textPrimary)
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
                    Text(current.measure == "set_yield" ? "Yield" : "Total yield").font(Metric.font(size: 13, weight: .semibold))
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
            Text(label).font(Metric.font(size: 12, weight: .semibold)).foregroundStyle(Palette.textSecondary)
            content()
        }
    }

    private func errorLine(_ text: String) -> some View {
        Text(text).font(Metric.font(size: 12)).foregroundStyle(Palette.danger)
    }
}

/// The level picker before creating a child (GoalDetailModal's needsLevelPicker): "What level of goal do
/// you want to create under …?", each level in its colours.
struct GoalLevelPicker: View {
    let model: GoalDetailModel
    let pick: (String) -> Void
    let back: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        VStack(alignment: .leading, spacing: 12) {
            (Text("What level of goal do you want to create under ")
                + Text(model.name).foregroundStyle(Color(hex: model.levels.color(for: model.goal ?? [:], dark: dark))).bold() + Text("?"))
                .font(Metric.font(size: 14)).foregroundStyle(Palette.textPrimary)
            ForEach(model.childTypes, id: \.self) { type in
                let goal: JSONValue = ["type": .string(type)]
                let color = model.levels.color(for: goal, dark: dark)
                Button { pick(type) } label: {
                    HStack(spacing: 10) {
                        GoalIcon(shape: model.levels.icon(for: goal), color: Color(hex: color),
                                 secondaryColor: Color(hex: model.levels.secondaryColor(for: goal, dark: dark)), isSmart: false, size: 20)
                        Text(typeDisplayName(type)).font(Metric.font(size: 15, weight: .semibold)).foregroundStyle(Color(hex: color))
                        Spacer()
                    }
                    .padding(.vertical, 12).padding(.horizontal, 14)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: color), lineWidth: 2))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button("← Back", action: back).font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
        }
    }
}
