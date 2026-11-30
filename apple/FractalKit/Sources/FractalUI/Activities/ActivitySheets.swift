import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// The modals Manage Activities opens.
enum ActivitySheet: Identifiable {
    case activity(JSONValue?, copy: Bool)
    case group(JSONValue?)
    case circuit(JSONValue?, copy: Bool)
    case metrics
    case tags

    var id: String {
        switch self {
        case .activity(let item, let copy): "activity:\(item?["id"]?.string ?? "new")\(copy ? ":copy" : "")"
        case .group(let item): "group:\(item?["id"]?.string ?? "new")"
        case .circuit(let item, let copy): "circuit:\(item?["id"]?.string ?? "new")\(copy ? ":copy" : "")"
        case .metrics: "metrics"
        case .tags: "tags"
        }
    }
}

struct ActivitySheetView: View {
    let sheet: ActivitySheet
    let model: ActivitiesModel
    var onCircuitCreated: () -> Void = {}

    var body: some View {
        switch sheet {
        case .activity(let activity, let copy): ActivityBuilderSheet(model: model, editing: copy ? nil : activity, seed: activity, copy: copy)
        case .group(let group): GroupBuilderSheet(model: model, editing: group)
        case .circuit(let circuit, let copy): CircuitBuilderSheet(model: model, circuit: circuit, copy: copy, onCreated: onCircuitCreated)
        case .metrics: ManageMetricsSheet(model: model)
        case .tags: ManageTagsSheet(model: model)
        }
    }
}

/// A web <select> over the activity groups ("(No Group)" first).
struct GroupSelect: View {
    let model: ActivitiesModel
    @Binding var groupId: String
    var excluding: String?

    var body: some View {
        SettingsSelect(options: [("", "(No Group)")] + model.groupChoices.filter { $0.id != excluding }.map { ($0.id, $0.label) },
                       value: $groupId)
    }
}

// MARK: ActivityBuilder

/// components/ActivityBuilder.jsx and activityBuilder/ActivityBuilderForm.jsx: name, description, group,
/// linked goals, Track Sets / Splits / Enable Metrics / Track Progress, how changes show, up to three
/// metrics (name, unit, best set, ×, progress), and two to five splits.
struct ActivityBuilderSheet: View {
    let model: ActivitiesModel
    let editing: JSONValue?
    let seed: JSONValue?
    let copy: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ActivityDraft()
    @State private var error: String?
    @State private var working = false
    @State private var pickingGoals = false
    @State private var removing: [String] = []

    private var title: String {
        let action = editing == nil ? "Create Activity" : "Edit Activity"
        let name = draft.name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? action : "\(action): \(name)"
    }

    var body: some View {
        WebModal(title: title, primary: editing == nil ? "Create Activity" : "Save Changes",
                 primaryDisabled: draft.name.trimmingCharacters(in: .whitespaces).isEmpty, working: working, error: error,
                 primaryAction: submit) {
            ModalField(label: "Activity Name") { WebTextField(placeholder: "e.g. Scale Practice", text: $draft.name) }
            ModalField(label: "Description") { WebTextField(placeholder: "Optional description", text: $draft.description, multiline: true) }
            ModalField(label: "Activity Group") { GroupSelect(model: model, groupId: groupBinding) }
            ModalField(label: "Linked Goals") {
                Button { pickingGoals = true } label: {
                    HStack {
                        Text(draft.goalIds.isEmpty ? "Link goals…" : "\(draft.goalIds.count) goal\(draft.goalIds.count == 1 ? "" : "s") linked")
                            .font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    }
                    .settingsField()
                }
                .buttonStyle(.plain)
            }
            FlowLayout(spacing: Metric.spacing("lg"), lineSpacing: 10) {
                WebCheckbox(label: "Track Sets", isOn: $draft.hasSets)
                WebCheckbox(label: "Track Splits", isOn: $draft.hasSplits)
                WebCheckbox(label: "Enable Metrics", isOn: Binding(get: { draft.hasMetrics }, set: { draft.setHasMetrics($0) }))
                if draft.hasMetrics { WebCheckbox(label: "Track Progress", isOn: $draft.trackProgress) }
            }
            if draft.hasMetrics && draft.trackProgress {
                ModalField(label: "Show changes as") {
                    SettingsSelect(options: [("", "Fractal default"), ("percent", "Percent (▲12%)"), ("absolute", "Absolute (+5)")],
                                   value: Binding(get: { draft.deltaDisplayMode ?? "" }, set: { draft.deltaDisplayMode = $0.isEmpty ? nil : $0 }))
                }
            }
            if draft.hasMetrics { metrics }
            if draft.hasSplits { splits }
        }
        .onAppear {
            if let seed { draft = ActivityDraft(seed, copy: copy) }
        }
        .overlay {
            if pickingGoals {
                GoalPicker(options: model.goalOptions, levels: model.goalLevels, initial: draft.goalIds,
                           apply: { draft.goalIds = $0 }, close: { pickingGoals = false })
            }
        }
        .alert("Remove metrics?", isPresented: Binding(get: { !removing.isEmpty }, set: { if !$0 { removing = [] } })) {
            Button("Remove and Save", role: .destructive) { save() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You are removing \(removing.count) metric(s): \(removing.map { "\"\($0)\"" }.joined(separator: ", ")). Historical session data for these metrics will be preserved but won't display on new sessions.")
        }
    }

    /// Choosing a group adds the goals it's linked to.
    private var groupBinding: Binding<String> {
        Binding(get: { draft.groupId }, set: { id in
            draft.groupId = id
            let linked = model.groups.first { $0["id"]?.string == id }?["associated_goal_ids"]?.array?.compactMap(\.string) ?? []
            draft.goalIds = Array(NSOrderedSet(array: draft.goalIds + linked)) as? [String] ?? draft.goalIds
        })
    }

    private var metrics: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Metrics").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                Spacer()
                if draft.metrics.count < ActivityDraft.maxMetrics {
                    Menu {
                        Button("New metric") { draft.metrics.append(.init()) }
                        ForEach(model.metricList, id: \.self) { metric in
                            Button("\(metric["name"]?.string ?? "") (\(metric["unit"]?.string ?? ""))") {
                                draft.metrics.append(.init(fractalMetricId: metric["id"]?.string, name: metric["name"]?.string ?? "",
                                                           unit: metric["unit"]?.string ?? "",
                                                           multiplicative: metric["is_multiplicative"]?.bool ?? true))
                            }
                        }
                    } label: { Text("+ Add Metric").font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.brand) }
                }
            }
            ForEach(Array(draft.metrics.indices), id: \.self) { index in
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    HStack(spacing: Metric.spacing("sm")) {
                        WebTextField(placeholder: "Name", text: $draft.metrics[index].name)
                        WebTextField(placeholder: "Unit", text: $draft.metrics[index].unit).frame(width: 96)
                        Button { draft.metrics.remove(at: index) } label: {
                            Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                                .frame(width: 32, height: 40)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove metric \(index + 1)")
                    }
                    FlowLayout(spacing: 14, lineSpacing: 6) {
                        if draft.hasSets {
                            WebCheckbox(label: "Best set", isOn: Binding(get: { draft.metrics[index].isBestSet }, set: { draft.setBestSet(index, $0) }))
                        }
                        WebCheckbox(label: "Multiplicative", isOn: $draft.metrics[index].multiplicative)
                        if draft.trackProgress {
                            WebCheckbox(label: "Track progress", isOn: Binding(get: { draft.metrics[index].trackProgress },
                                                                                set: { draft.setMetricProgress(index, $0) }))
                        }
                    }
                }
                .padding(10)
                .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
            }
        }
    }

    private var splits: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack {
                Text("Splits").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                Spacer()
                if draft.splits.count < ActivityDraft.maxSplits {
                    Button("+ Add Split") { draft.splits.append(.init(name: "Split #\(draft.splits.count + 1)")) }
                        .font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.brand)
                }
            }
            ForEach(Array(draft.splits.indices), id: \.self) { index in
                HStack(spacing: Metric.spacing("sm")) {
                    WebTextField(placeholder: "Split name", text: $draft.splits[index].name)
                    if draft.splits.count > 2 {
                        Button { draft.splits.remove(at: index) } label: {
                            Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                                .frame(width: 32, height: 40)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove split \(index + 1)")
                    }
                }
            }
        }
    }

    private func submit() {
        if draft.hasMetrics, case .failure(let failure) = draft.validMetrics() { error = failure.message; return }
        let removed = editing == nil ? [] : draft.removedMetrics(from: editing)
        if !removed.isEmpty { removing = removed; return }
        save()
    }

    private func save() {
        working = true
        Task {
            do {
                try await model.save(activity: editing?["id"]?.string, draft)
                dismiss()
            } catch {
                self.error = OnlineAction.message(error)
            }
            working = false
        }
    }
}

// MARK: GroupBuilder

/// GroupBuilderModal: name, description, parent group (not itself or under itself), linked goals.
struct GroupBuilderSheet: View {
    let model: ActivitiesModel
    let editing: JSONValue?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""
    @State private var parentId = ""
    @State private var goalIds: [String] = []
    @State private var goalsChanged = false
    @State private var pickingGoals = false
    @State private var error: String?
    @State private var working = false

    var body: some View {
        WebModal(title: editing == nil ? "Create Group" : "Edit Group", primary: editing == nil ? "Create Group" : "Save Changes",
                 primaryDisabled: name.trimmingCharacters(in: .whitespaces).isEmpty, working: working, error: error, primaryAction: save) {
            ModalField(label: "Name") { WebTextField(placeholder: "e.g. Technique", text: $name) }
            ModalField(label: "Description") { WebTextField(placeholder: "Optional description", text: $description, multiline: true) }
            ModalField(label: "Parent Group") {
                SettingsSelect(options: [("", "(Top level)")] + model.groupChoices.filter { !descendants.contains($0.id) }.map { ($0.id, $0.label) },
                               value: $parentId)
            }
            ModalField(label: "Linked Goals", hint: "Activities added to this group are linked to these goals.") {
                Button { pickingGoals = true } label: {
                    HStack {
                        Text(goalIds.isEmpty ? "Link goals…" : "\(goalIds.count) goal\(goalIds.count == 1 ? "" : "s") linked")
                            .font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    }
                    .settingsField()
                }
                .buttonStyle(.plain)
            }
        }
        .onAppear {
            name = editing?["name"]?.string ?? ""
            description = editing?["description"]?.string ?? ""
            parentId = editing?["parent_id"]?.string ?? ""
            goalIds = editing?["associated_goal_ids"]?.array?.compactMap(\.string) ?? []
        }
        .overlay {
            if pickingGoals {
                GoalPicker(options: model.goalOptions, levels: model.goalLevels, initial: goalIds,
                           apply: { goalIds = $0; goalsChanged = true }, close: { pickingGoals = false })
            }
        }
    }

    /// The group and everything under it, which can't be its parent.
    private var descendants: Set<String> {
        guard let id = editing?["id"]?.string else { return [] }
        var result: Set<String> = [id]
        var grew = true
        while grew {
            grew = false
            for group in model.groups {
                if let parent = group["parent_id"]?.string, result.contains(parent), let child = group["id"]?.string, result.insert(child).inserted {
                    grew = true
                }
            }
        }
        return result
    }

    private func save() {
        working = true
        Task {
            do {
                try await model.save(group: editing?["id"]?.string, name: name.trimmingCharacters(in: .whitespaces), description: description,
                                     parentId: parentId.isEmpty ? nil : parentId, goalIds: goalsChanged || editing == nil ? goalIds : nil)
                dismiss()
            } catch {
                self.error = OnlineAction.message(error)
            }
            working = false
        }
    }
}

// MARK: CircuitBuilder

/// CircuitBuilderModal: name, description, group, and the activities in the order each round runs them.
struct CircuitBuilderSheet: View {
    let model: ActivitiesModel
    let circuit: JSONValue?
    let copy: Bool
    var onCreated: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""
    @State private var groupId = ""
    @State private var slots: [JSONValue] = []
    @State private var picking = false
    @State private var error: String?
    @State private var working = false

    static let maxSlots = 50

    private var editing: Bool { circuit?["id"] != nil && !copy }

    private var title: String {
        let action = editing ? "Edit Circuit" : "Create Circuit"
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? action : "\(action): \(trimmed)"
    }

    var body: some View {
        WebModal(title: title, primary: "Save Circuit", working: working, error: error, primaryAction: save) {
            ModalField(label: "Name") { WebTextField(placeholder: "", text: $name) }
            ModalField(label: "Description") { WebTextField(placeholder: "", text: $description, multiline: true) }
            ModalField(label: "Activity Group") { GroupSelect(model: model, groupId: $groupId) }
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                    Text("Activity order").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    Text("Each round performs one result from every slot.").font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                }
                Spacer()
                Button("+ Add Activity") { picking = true }.buttonStyle(SmallButtonStyle())
            }
            ForEach(Array(slots.enumerated()), id: \.offset) { index, slot in
                let activity = model.activities.first { $0["id"]?.string == slot["activity_definition_id"]?.string }
                HStack(spacing: Metric.spacing("sm")) {
                    Text("\(index + 1).").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
                    Text(activity?["name"]?.string ?? "Activity").font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    Spacer()
                    Button("↑") { slots.swapAt(index, index - 1) }.buttonStyle(SmallButtonStyle()).disabled(index == 0)
                        .accessibilityLabel("Move activity up")
                    Button("↓") { slots.swapAt(index, index + 1) }.buttonStyle(SmallButtonStyle()).disabled(index == slots.count - 1)
                        .accessibilityLabel("Move activity down")
                    Button { slots.remove(at: index) } label: {
                        Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.textSecondary).frame(width: 28, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(activity?["name"]?.string ?? "activity \(index + 1)")")
                }
                .padding(10)
                .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
            }
        }
        .onAppear {
            name = circuit?["name"]?.string.map { copy ? "\($0) (Copy)" : $0 } ?? ""
            description = circuit?["description"]?.string ?? ""
            groupId = circuit?["group_id"]?.string ?? ""
            slots = (circuit?["slots"]?.array ?? []).map { slot in
                var row: [String: JSONValue] = ["activity_definition_id": slot["activity_definition_id"] ?? .null]
                if !copy, let id = slot["id"] { row["id"] = id }
                return .object(row)
            }
        }
        .overlay {
            if picking {
                ActivityPicker(activities: model.activities, groups: model.groups, initial: [], apply: { ids in
                    for id in ids where slots.count < Self.maxSlots { slots.append(["activity_definition_id": .string(id)]) }
                }, close: { picking = false }, title: "Select an activity")
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { error = "Circuit name is required."; return }
        guard !slots.isEmpty else { error = "Add at least one activity."; return }
        working = true
        Task {
            do {
                try await model.save(circuit: editing ? circuit : nil, name: trimmed, description: description.trimmingCharacters(in: .whitespaces),
                                     groupId: groupId.isEmpty ? nil : groupId, slots: slots)
                if !editing { onCreated() }
                dismiss()
            } catch {
                self.error = OnlineAction.message(error)
            }
            working = false
        }
    }
}

// MARK: ManageMetrics

/// ManageMetricsModal: the fractal's shared metrics; each created, copied, edited or deleted.
struct ManageMetricsSheet: View {
    let model: ActivitiesModel
    @State private var editing: JSONValue?
    @State private var form = MetricForm()
    @State private var formOpen = false
    @State private var deleting: JSONValue?
    @State private var error: String?
    @State private var working = false

    struct MetricForm {
        var name = "", unit = "", description = "", defaultValue = "", predefined = "", min = "", max = ""
        var inputType = "number"
        var multiplicative = true, additive = true
        var higherIsBetter: Bool?

        init() {}

        init(_ metric: JSONValue) {
            name = metric["name"]?.string ?? ""
            unit = metric["unit"]?.string ?? ""
            description = metric["description"]?.string ?? ""
            inputType = metric["input_type"]?.string ?? "number"
            defaultValue = metric["default_value"]?.number.map { Prescription.format($0, precision: 4) } ?? ""
            predefined = (metric["predefined_values"]?.array ?? []).compactMap { $0.number.map { Prescription.format($0, precision: 4) } }
                .joined(separator: ", ")
            min = metric["min_value"]?.number.map { Prescription.format($0, precision: 4) } ?? ""
            max = metric["max_value"]?.number.map { Prescription.format($0, precision: 4) } ?? ""
            multiplicative = metric["is_multiplicative"]?.bool ?? true
            additive = metric["is_additive"]?.bool ?? true
            higherIsBetter = metric["higher_is_better"]?.bool
        }

        func number(_ text: String) -> JSONValue { Double(text.trimmingCharacters(in: .whitespaces)).map(JSONValue.number) ?? .null }

        func payload(_ base: JSONValue?) -> JSONValue {
            let values = predefined.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            return [
                "name": .string(name.trimmingCharacters(in: .whitespaces)), "unit": .string(unit.trimmingCharacters(in: .whitespaces)),
                "is_multiplicative": .bool(multiplicative), "is_additive": .bool(additive),
                "input_type": .string(inputType), "precision": base?["precision"] ?? 2,
                "default_value": number(defaultValue), "higher_is_better": higherIsBetter.map(JSONValue.bool) ?? .null,
                "predefined_values": values.isEmpty ? .null : .array(values.map(JSONValue.number)),
                "min_value": number(min), "max_value": number(max),
                "description": description.trimmingCharacters(in: .whitespaces).isEmpty ? .null : .string(description.trimmingCharacters(in: .whitespaces)),
            ]
        }
    }

    var body: some View {
        WebModal(title: formOpen ? (editing == nil ? "New Metric" : "Edit Metric") : "Manage Metrics",
                 primary: formOpen ? "Save Metric" : nil,
                 primaryDisabled: form.name.trimmingCharacters(in: .whitespaces).isEmpty || form.unit.trimmingCharacters(in: .whitespaces).isEmpty,
                 working: working, error: error, primaryAction: save) {
            if formOpen { formBody } else { list }
        }
        .alert("Delete Metric", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { metric in
            Button("Delete", role: .destructive) { run { try await model.delete(metric: metric["id"]?.string ?? "") } }
            Button("Cancel", role: .cancel) {}
        } message: { metric in Text("Delete \"\(metric["name"]?.string ?? "")\"? Activities using it keep their own copy.") }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Shared metrics activities can use, with their units and how they total.").font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
            Button("+ New Metric") { editing = nil; form = MetricForm(); formOpen = true }.buttonStyle(SmallButtonStyle(variant: .primary))
            if model.metricList.isEmpty {
                Text("No metrics yet.").font(Metric.font("sm")).foregroundStyle(Palette.textMuted).padding(.vertical, Metric.spacing("md"))
            }
            ForEach(model.metricList, id: \.self) { metric in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        Text("\(metric["name"]?.string ?? "") (\(metric["unit"]?.string ?? ""))").font(Metric.font("md", weight: .semibold))
                            .foregroundStyle(Palette.textPrimary)
                        HStack(spacing: Metric.spacing("xs")) {
                            if metric["is_multiplicative"]?.bool != false { Indicator(text: "×", color: Palette.textSecondary) }
                            if metric["is_additive"]?.bool != false { Indicator(text: "+", color: Palette.textSecondary) }
                            if let type = metric["input_type"]?.string, type != "number" { Indicator(text: type, color: Palette.textSecondary) }
                        }
                    }
                    Spacer()
                    Menu {
                        Button("Edit") { editing = metric; form = MetricForm(metric); formOpen = true }
                        Button("Copy") { editing = nil; form = MetricForm(metric); form.name += " (Copy)"; formOpen = true }
                        Button("Delete", role: .destructive) { deleting = metric }
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(Palette.textSecondary).frame(width: 36, height: 36)
                    }
                    .accessibilityLabel("Options for \(metric["name"]?.string ?? "")")
                }
                .padding(10)
                .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
            }
        }
        .task { await model.metrics.load() }
    }

    @ViewBuilder private var formBody: some View {
        Button("← Back to metrics") { formOpen = false; error = nil }.font(Metric.font("sm")).foregroundStyle(Palette.brand).buttonStyle(.plain)
        ModalField(label: "Name *") { WebTextField(placeholder: "Reps, Weight, Distance...", text: $form.name) }
        ModalField(label: "Unit *") { WebTextField(placeholder: "reps, lbs, km...", text: $form.unit) }
        ModalField(label: "Input type") {
            ToggleTabs(items: [("number", "Number"), ("duration", "Duration"), ("select", "Predefined")], value: $form.inputType)
        }
        WebCheckbox(label: "Multiplicative (×) — counts toward yield", isOn: $form.multiplicative)
        WebCheckbox(label: "Additive (+) — totals across sets", isOn: $form.additive)
        ModalField(label: "Trend direction") {
            ToggleTabs(items: [("neutral", "Neutral"), ("higher", "Higher is better"), ("lower", "Lower is better")],
                       value: Binding(get: { form.higherIsBetter.map { $0 ? "higher" : "lower" } ?? "neutral" },
                                      set: { form.higherIsBetter = $0 == "neutral" ? nil : $0 == "higher" }))
        }
        ModalField(label: "Default value") { WebTextField(placeholder: "", text: $form.defaultValue) }
        ModalField(label: "Predefined values", hint: "Comma-separated, e.g. 60, 80, 100") { WebTextField(placeholder: "", text: $form.predefined) }
        HStack(spacing: Metric.spacing("md")) {
            ModalField(label: "Min value") { WebTextField(placeholder: "", text: $form.min) }
            ModalField(label: "Max value") { WebTextField(placeholder: "", text: $form.max) }
        }
        ModalField(label: "Description") { WebTextField(placeholder: "", text: $form.description, multiline: true) }
    }

    private func save() {
        working = true
        Task {
            do {
                try await model.save(metric: editing?["id"]?.string, form.payload(editing))
                formOpen = false
                error = nil
            } catch {
                self.error = OnlineAction.message(error)
            }
            working = false
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task { do { error = nil; try await action() } catch { self.error = OnlineAction.message(error) } }
    }
}

// MARK: ManageActivityTags

/// ManageActivityTagsModal: the tag catalog by family; tags created, renamed, recoloured, moved between
/// families, archived and restored; families created, renamed and deleted.
struct ManageTagsSheet: View {
    let model: ActivitiesModel
    @State private var search = ""
    @State private var status = "active"
    @State private var draft: Draft?
    @State private var error: String?
    @State private var working = false
    @State private var deletingFamily: JSONValue?
    @Environment(AppModel.self) private var app

    struct Draft {
        var tag: JSONValue?
        var family: JSONValue?
        var isFamily = false
        var name = ""
        var color = "#6b7280"
        var familyId = ""
        var singleSelect = false
    }

    static let colors = ["#6b7280", "#ef4444", "#f97316", "#eab308", "#22c55e", "#14b8a6", "#3b82f6", "#8b5cf6", "#ec4899"]

    private var families: [JSONValue] {
        (model.tags.value?["families"]?.array ?? []).sorted { ($0["sort_order"]?.number ?? 0) < ($1["sort_order"]?.number ?? 0) }
    }

    private var tags: [JSONValue] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        return (model.tags.value?["tags"]?.array ?? []).filter { tag in
            let archived = tag["archived_at"]?.string != nil || tag["is_archived"]?.bool == true
            let statusMatches = status == "all" || (status == "archived") == archived
            return statusMatches && (query.isEmpty || (tag["name"]?.string ?? "").lowercased().contains(query))
        }
    }

    var body: some View {
        WebModal(title: draft == nil ? "Manage Tags" : draft?.isFamily == true ? (draft?.family == nil ? "New Tag Family" : "Edit Tag Family")
                 : (draft?.tag == nil ? "New Tag" : "Edit Tag"),
                 primary: draft == nil ? nil : "Save", primaryDisabled: (draft?.name ?? "").trimmingCharacters(in: .whitespaces).isEmpty,
                 working: working, error: error, primaryAction: save) {
            if draft != nil { form } else { catalog }
        }
        .task { await model.tags.load() }
        .alert("Delete Tag Family", isPresented: Binding(get: { deletingFamily != nil }, set: { if !$0 { deletingFamily = nil } }),
               presenting: deletingFamily) { family in
            Button("Delete", role: .destructive) { run { try await model.delete(family: family) } }
            Button("Cancel", role: .cancel) {}
        } message: { family in Text("Delete \"\(family["name"]?.string ?? "")\"? Its tags move to Other tags.") }
    }

    @ViewBuilder private var catalog: some View {
        HStack(spacing: Metric.spacing("sm")) {
            Button("New tag") { draft = Draft() }.buttonStyle(SmallButtonStyle(variant: .primary))
            Button("New tag family") { draft = Draft(isFamily: true) }.buttonStyle(SmallButtonStyle())
        }
        WebTextField(placeholder: "Search tags", text: $search)
        ToggleTabs(items: [("active", "Active"), ("archived", "Archived"), ("all", "All status")], value: $status)
        let grouped = families.map { family in (family as JSONValue?, tags.filter { $0["family_id"]?.string == family["id"]?.string }) }
        let familyIds = Set(families.compactMap { $0["id"]?.string })
        let other = tags.filter { !familyIds.contains($0["family_id"]?.string ?? "") }
        ForEach(Array((grouped + [(nil, other)]).enumerated()), id: \.offset) { _, entry in
            let (family, rows) = entry
            if family != nil || !rows.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(family?["name"]?.string ?? (families.isEmpty ? "Tags" : "Other tags")).font(Metric.font("sm", weight: .semibold))
                            .foregroundStyle(Palette.textSecondary)
                        if family?["single_select"]?.bool == true { Indicator(text: "one at a time", color: Palette.textMuted) }
                        Spacer()
                        if let family {
                            Menu {
                                Button("Edit family") {
                                    draft = Draft(family: family, isFamily: true, name: family["name"]?.string ?? "",
                                                  singleSelect: family["single_select"]?.bool ?? false)
                                }
                                Button("Delete family", role: .destructive) { deletingFamily = family }
                            } label: { Image(systemName: "ellipsis").foregroundStyle(Palette.textSecondary).frame(width: 32, height: 28) }
                        }
                    }
                    if rows.isEmpty {
                        Text("No tags").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    }
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { idx, tag in
                            let archived = tag["archived_at"]?.string != nil || tag["is_archived"]?.bool == true
                            let tagId = tag["id"]?.string ?? ""
                            let usage = Int(tag["usage_count"]?.number ?? tag["instance_count"]?.number ?? 0)
                            let others = tags.filter { ($0["id"]?.string ?? "") != tagId }
                            Menu {
                                Button("Edit") {
                                    draft = Draft(tag: tag, name: tag["name"]?.string ?? "", color: tag["color"]?.string ?? Self.colors[0],
                                                  familyId: tag["family_id"]?.string ?? "")
                                }
                                if idx > 0 {
                                    Button("Move earlier") {
                                        var ids = rows.compactMap { $0["id"]?.string }
                                        ids.swapAt(idx, idx - 1)
                                        run {
                                            _ = try await OnlineAction.send(app, "PUT", "\(model.rootId)/activity-tags/reorder",
                                                                            body: ["tag_ids": .array(ids.map(JSONValue.string))])
                                            await model.tags.load()
                                        }
                                    }
                                }
                                if idx < rows.count - 1 {
                                    Button("Move later") {
                                        var ids = rows.compactMap { $0["id"]?.string }
                                        ids.swapAt(idx, idx + 1)
                                        run {
                                            _ = try await OnlineAction.send(app, "PUT", "\(model.rootId)/activity-tags/reorder",
                                                                            body: ["tag_ids": .array(ids.map(JSONValue.string))])
                                            await model.tags.load()
                                        }
                                    }
                                }
                                if !others.isEmpty {
                                    Menu("Merge into…") {
                                        ForEach(others, id: \.self) { target in
                                            if let targetId = target["id"]?.string {
                                                Button(target["name"]?.string ?? "Tag") {
                                                    run {
                                                        _ = try await OnlineAction.send(app, "POST", "\(model.rootId)/activity-tags/\(tagId)/merge",
                                                                                        body: ["target_tag_id": .string(targetId)])
                                                        await model.tags.load()
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                if usage > 0 {
                                    Text("Used \(usage) time\(usage == 1 ? "" : "s")")
                                }
                                Button(archived ? "Restore" : "Archive") { run { try await model.setArchived(tag: tag, !archived) } }
                            } label: {
                                HStack(spacing: 6) {
                                    Circle().fill(Color(hex: tag["color"]?.string ?? Self.colors[0])).frame(width: 8, height: 8)
                                    Text(tag["name"]?.string ?? "").font(Metric.font("xs", weight: .medium))
                                        .foregroundStyle(archived ? Palette.textMuted : Palette.textPrimary)
                                        .strikethrough(archived)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Palette.input, in: Capsule())
                                .overlay(Capsule().strokeBorder(Palette.border, lineWidth: 1))
                            }
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
            }
        }
    }

    @ViewBuilder private var form: some View {
        Button("← Back to tags") { draft = nil; error = nil }.font(Metric.font("sm")).foregroundStyle(Palette.brand).buttonStyle(.plain)
        ModalField(label: "Name") { WebTextField(placeholder: "", text: Binding(get: { draft?.name ?? "" }, set: { draft?.name = $0 })) }
        if draft?.isFamily == true {
            WebCheckbox(label: "Pick one tag at a time from this family",
                        isOn: Binding(get: { draft?.singleSelect ?? false }, set: { draft?.singleSelect = $0 }))
        } else {
            ModalField(label: "Colour") {
                HStack(spacing: Metric.spacing("sm")) {
                    ForEach(Self.colors, id: \.self) { color in
                        Button { draft?.color = color } label: {
                            Circle().fill(Color(hex: color)).frame(width: 26, height: 26)
                                .overlay(Circle().strokeBorder(Palette.textPrimary, lineWidth: draft?.color == color ? 2 : 0))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(color)
                    }
                }
            }
            ModalField(label: "Family") {
                SettingsSelect(options: [("", "Other tags")] + families.compactMap { family in family["id"]?.string.map { ($0, family["name"]?.string ?? "") } },
                               value: Binding(get: { draft?.familyId ?? "" }, set: { draft?.familyId = $0 }))
            }
        }
    }

    private func save() {
        guard let draft else { return }
        working = true
        Task {
            do {
                if draft.isFamily {
                    try await model.save(family: draft.family, name: draft.name, singleSelect: draft.singleSelect)
                } else {
                    try await model.save(tag: draft.tag, name: draft.name, color: draft.color, familyId: draft.familyId.isEmpty ? nil : draft.familyId)
                }
                self.draft = nil
                error = nil
            } catch {
                self.error = OnlineAction.message(error)
            }
            working = false
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task { do { error = nil; try await action() } catch { self.error = OnlineAction.message(error) } }
    }
}
