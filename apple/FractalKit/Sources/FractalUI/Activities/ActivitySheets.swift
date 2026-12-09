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
    var onCircuitCreated: (JSONValue?) -> Void = { _ in }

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
    var label: String? = nil
    let model: ActivitiesModel
    @Binding var groupId: String
    var excluding: String?

    var body: some View {
        FGSelect(label: label,
                 options: [("", "(No Group)")] + model.groupChoices.filter { $0.id != excluding }.map { ($0.id, $0.label) },
                 selection: $groupId)
    }
}

// MARK: ActivityBuilder

/// components/ActivityBuilder.jsx and activityBuilder/ActivityBuilderForm.jsx.
/// @web ActivityBuilder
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

    /// Sizes the web renders from atoms and inline styles rather than ActivityBuilder.module.css's rules
    /// (those come from WebCSS.ActivityBuilder).
    private enum Web {
        static let flagsLineGap: CGFloat = 10
        static let metricUnitWidth: CGFloat = 96
        static let removeButtonWidth: CGFloat = 32
        static let removeButtonHeight: CGFloat = 40
    }

    private var title: String {
        let action = editing == nil ? "Create Activity" : "Edit Activity"
        let name = draft.name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? action : "\(action): \(name)"
    }

    var body: some View {
        WebModal(title: title, primary: editing == nil ? "Create Activity" : "Save Activity",
                 primaryDisabled: false, working: working, footerFill: true, error: error,
                 primaryAction: submit) {
            VStack(alignment: .leading, spacing: WebCSS.ActivityBuilder.formGrid.gap) {
                FGTextField("Activity Name", text: $draft.name, placeholder: "e.g. Scale Practice")
                FGTextField("Description", text: $draft.description, placeholder: "Optional description", axis: .vertical, rows: 3)
                GroupSelect(label: "Activity Group", model: model, groupId: groupBinding)

                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    HStack {
                        Text("Associated Goals (\(draft.goalIds.count))")
                            .font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textSecondary)
                        Spacer()
                        Button("Select Goals") { pickingGoals = true }
                            .font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.brand)
                            .buttonStyle(BareButtonStyle())
                    }
                    Text("Goals with associated activities meet the SMART \"Achievable\" criterion")
                        .font(Metric.font(size: WebCSS.ActivityBuilder.helperText.fontSize)).foregroundStyle(Palette.textMuted)
                }

                FlowLayout(spacing: WebCSS.ActivityBuilder.flagsContainer.gap, lineSpacing: Web.flagsLineGap) {
                    Toggle("Track Sets", isOn: $draft.hasSets).toggleStyle(.fgCheckbox)
                    Toggle("Track Splits", isOn: $draft.hasSplits).toggleStyle(.fgCheckbox)
                    Toggle("Enable Metrics", isOn: Binding(get: { draft.hasMetrics }, set: { draft.setHasMetrics($0) })).toggleStyle(.fgCheckbox)
                    if draft.hasMetrics { Toggle("Track Progress", isOn: $draft.trackProgress).toggleStyle(.fgCheckbox) }
                }

                if draft.hasMetrics && draft.trackProgress {
                    FGSelect(label: "Delta display (overrides root setting)",
                             options: [("", "Inherit from root"), ("percent", "Percent (▲12%)"), ("absolute", "Absolute (+5)")],
                             selection: Binding(get: { draft.deltaDisplayMode ?? "" }, set: { draft.deltaDisplayMode = $0.isEmpty ? nil : $0 }))
                }
                if draft.hasSplits { splits }
                if draft.hasMetrics { metrics }
            }
        }
        .onAppear {
            if let seed { draft = ActivityDraft(seed, copy: copy) }
        }
        .accessibilityHidden(pickingGoals)
        .fgModal(isPresented: $pickingGoals) {
            FGGoalPickerModal(variant: .associate, title: "Associate \"\(draft.name)\"",
                              options: model.goalOptions, levels: model.goalLevels, initial: draft.goalIds,
                              showAncestorControls: false, showClear: false, requireChange: true,
                              confirmLabelForCount: { $0 > 0 ? "Associate \($0) \($0 == 1 ? "Goal" : "Goals")" : "Save Associations" },
                              apply: { draft.goalIds = $0 }, close: { pickingGoals = false })
        }
        .fgModal(isPresented: Binding(get: { !removing.isEmpty }, set: { if !$0 { removing = [] } })) {
            DeleteConfirmView(title: "Removing Metrics",
                              message: "You are removing \(removing.count) metric(s): \(removing.map { "\"\($0)\"" }.joined(separator: ", ")). Historical session data for these metrics will be preserved but won't display on new sessions.",
                              confirmText: "Save Anyway") {
                removing = []
                save()
                return true
            }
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
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack {
                Text("Metrics (Max 3)").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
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
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    HStack(spacing: Metric.spacing("sm")) {
                        FGTextField(text: $draft.metrics[index].name, placeholder: "Name")
                        FGTextField(text: $draft.metrics[index].unit, placeholder: "Unit")
                            .frame(width: Web.metricUnitWidth)
                        Button { draft.metrics.remove(at: index) } label: {
                            FGIcon(WebIcons.close, size: 14).foregroundStyle(Palette.textSecondary)
                                .frame(width: Web.removeButtonWidth, height: Web.removeButtonHeight)
                        }
                        .buttonStyle(BareButtonStyle())
                        .accessibilityLabel("Remove metric \(index + 1)")
                    }
                    FlowLayout(spacing: WebCSS.ActivityBuilder.metricFlags.gap, lineSpacing: Metric.spacing("xs")) {
                        if draft.hasSets {
                            Toggle("Best set", isOn: Binding(get: { draft.metrics[index].isBestSet }, set: { draft.setBestSet(index, $0) }))
                                .toggleStyle(.fgCheckbox)
                        }
                        Toggle("Multiplicative", isOn: $draft.metrics[index].multiplicative).toggleStyle(.fgCheckbox)
                        if draft.trackProgress {
                            Toggle("Track progress", isOn: Binding(get: { draft.metrics[index].trackProgress },
                                                                     set: { draft.setMetricProgress(index, $0) }))
                                .toggleStyle(.fgCheckbox)
                        }
                    }
                }
                .padding(WebCSS.ActivityBuilder.metricCard.padding)
                .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: WebCSS.ActivityBuilder.metricCard.borderRadius))
                .overlay(RoundedRectangle(cornerRadius: WebCSS.ActivityBuilder.metricCard.borderRadius).strokeBorder(Palette.border, lineWidth: 1))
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
                    FGTextField(text: $draft.splits[index].name, placeholder: "Split name")
                    if draft.splits.count > 2 {
                        Button { draft.splits.remove(at: index) } label: {
                            FGIcon(WebIcons.close, size: 14).foregroundStyle(Palette.textSecondary)
                                .frame(width: Web.removeButtonWidth, height: Web.removeButtonHeight)
                        }
                        .buttonStyle(BareButtonStyle())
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
/// @web modals/GroupBuilderModal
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

    /// GroupBuilderModal.jsx inline styles.
    private enum Web {
        static let gap: CGFloat = 15
        static let labelSize: CGFloat = 12
        static let hintSize: CGFloat = 11
        static let footerGap: CGFloat = 10
        static let bodyVerticalPad: CGFloat = 8 // web: client/src/components/modals/GroupBuilderModal.jsx
    }

    var body: some View {
        WebModal(title: editing == nil ? "Create Group" : "Edit Group", error: error, usesModalBody: false) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: Web.gap) {
                    FGTextField("Name", text: $name)
                    FGTextField("Description", text: $description, axis: .vertical, rows: 3)
                    FGSelect(label: "Parent Group (Optional)",
                             options: [("", "(No Parent – Root Level)")] + model.groupChoices.filter { !descendants.contains($0.id) }.map { ($0.id, $0.label) },
                             selection: $parentId)

                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        HStack {
                            Text("Linked Goals").font(Metric.font(size: Web.labelSize)).foregroundStyle(Palette.textMuted)
                            Spacer()
                            Button(goalIds.isEmpty ? "Link Goals" : "Edit Linked Goals") { pickingGoals = true }
                                .font(Metric.font(size: Web.labelSize)).foregroundStyle(Palette.brand)
                                .buttonStyle(BareButtonStyle())
                        }
                        if goalIds.isEmpty {
                            Text("No linked goals").font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                        } else {
                            Text("\(goalIds.count) goal\(goalIds.count == 1 ? "" : "s") linked")
                                .font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                        }
                        Text("All activities in this group will be linked to these goals.")
                            .font(Metric.font(size: Web.hintSize)).foregroundStyle(Palette.textMuted)
                    }
                }
                .padding(ComponentSpecs.modalBody.root.padding)
                .padding(.vertical, Web.bodyVerticalPad)

                FGModalFooter {
                    VStack(spacing: Web.footerGap) {
                        Button(working ? "Saving..." : "Save", action: save)
                            .buttonStyle(.fg(.primary, fullWidth: true))
                            .disabled(working)
                        Button("Cancel") { dismiss() }
                            .buttonStyle(.fg(.secondary, fullWidth: true))
                    }
                }
            }
        }
        .onAppear {
            name = editing?["name"]?.string ?? ""
            description = editing?["description"]?.string ?? ""
            parentId = editing?["parent_id"]?.string ?? ""
            goalIds = editing?["associated_goal_ids"]?.array?.compactMap(\.string) ?? []
        }
        .accessibilityHidden(pickingGoals)
        .fgModal(isPresented: $pickingGoals) {
            FGGoalPickerModal(variant: .associate, title: name.isEmpty ? "Link Goals" : "Link Goals: \(name)",
                              options: model.goalOptions, levels: model.goalLevels, initial: goalIds,
                              showAncestorControls: false, showClear: false,
                              footerHint: "All activities in this group will be linked to these goals.",
                              apply: { goalIds = $0; goalsChanged = true }, close: { pickingGoals = false })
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
/// @web circuits/CircuitBuilderModal
struct CircuitBuilderSheet: View {
    let model: ActivitiesModel
    let circuit: JSONValue?
    let copy: Bool
    var onCreated: (JSONValue?) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""
    @State private var groupId = ""
    @State private var slots: [JSONValue] = []
    @State private var picking = false
    @State private var error: String?
    @State private var working = false

    static let maxSlots = 50

    /// CircuitBuilderModal.module.css spacing.
    private enum Web {
        static let formGap: CGFloat = 18
        static let headerTop: CGFloat = 18
        static let headerGap: CGFloat = 16
        static let slotPadding: CGFloat = 10
        static let removeWidth: CGFloat = 28
        static let removeHeight: CGFloat = 32
        static let formVerticalPad: CGFloat = 32 // web: client/src/components/circuits/CircuitBuilderModal.module.css .form
    }

    private var editing: Bool { circuit?["id"] != nil && !copy }

    private var title: String {
        let action = editing ? "Edit Circuit" : "Create Circuit"
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? action : "\(action): \(trimmed)"
    }

    var body: some View {
        WebModal(title: title, primary: "Save Circuit", working: working, error: error, primaryAction: save) {
            VStack(alignment: .leading, spacing: Web.formGap) {
                FGTextField("Name", text: $name)
                FGTextField("Description", text: $description, axis: .vertical, rows: 3)
                GroupSelect(label: "Activity Group", model: model, groupId: $groupId)

                VStack(alignment: .leading, spacing: Web.headerGap) {
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        Text("Activity order").font(Metric.font("lg", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Text("Each round performs one result from every slot.").font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                    }
                    Button("+ Add Activity") { picking = true }
                        .buttonStyle(.fg(.secondary, fullWidth: true))
                }
                .padding(.top, Web.headerTop)
                .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }

                ForEach(Array(slots.enumerated()), id: \.offset) { index, slot in
                    let activity = model.activities.first { $0["id"]?.string == slot["activity_definition_id"]?.string }
                    HStack(spacing: Metric.spacing("sm")) {
                        Text("\(index + 1).").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
                        Text(activity?["name"]?.string ?? "Activity").font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                        Spacer()
                        Button("↑") { slots.swapAt(index, index - 1) }.buttonStyle(.fg(.secondary, size: .sm)).disabled(index == 0)
                            .accessibilityLabel("Move activity up")
                        Button("↓") { slots.swapAt(index, index + 1) }.buttonStyle(.fg(.secondary, size: .sm)).disabled(index == slots.count - 1)
                            .accessibilityLabel("Move activity down")
                        Button { slots.remove(at: index) } label: {
                            FGIcon(WebIcons.close, size: 12).foregroundStyle(Palette.textSecondary)
                                .frame(width: Web.removeWidth, height: Web.removeHeight)
                        }
                        .buttonStyle(BareButtonStyle())
                        .accessibilityLabel("Remove \(activity?["name"]?.string ?? "activity \(index + 1)")")
                    }
                    .padding(Web.slotPadding)
                    .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
                }
            }
            .padding(.vertical, Web.formVerticalPad)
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
                FGActivityPickerModal(activities: model.activities, groups: model.groups, initial: [], apply: { ids in
                    for id in ids where slots.count < Self.maxSlots { slots.append(["activity_definition_id": .string(id)]) }
                }, close: { picking = false }, title: "Select an activity", allowGroupSelection: false)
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
                let created = try await model.save(circuit: editing ? circuit : nil, name: trimmed,
                                                   description: description.trimmingCharacters(in: .whitespaces),
                                                   groupId: groupId.isEmpty ? nil : groupId, slots: slots)
                if !editing { onCreated(created) }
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
/// @web modals/ManageMetricsModal
struct ManageMetricsSheet: View {
    let model: ActivitiesModel
    @State private var editing: JSONValue?
    @State private var copyingFrom: String?
    @State private var form = MetricForm()
    @State private var deleting: JSONValue?
    @State private var error: String?
    @State private var working = false

    /// ManageMetricsModal.module.css metrics.
    private enum Web {
        static let sectionPadding: CGFloat = 24
        static let headingSize: CGFloat = 14
        static let headingTracking: CGFloat = 0.7
        static let fieldGap: CGFloat = 12
        static let rowPaddingV: CGFloat = 10
        static let rowPaddingH: CGFloat = 12
        static let hintSize: CGFloat = 11
    }

    struct MetricForm {
        var name = "", unit = "", description = "", defaultValue = "", predefined = "", min = "", max = ""
        var inputType = "number"
        var precision = 2
        var multiplicative = true, additive = true
        var higherIsBetter: Bool?

        init() {}

        init(_ metric: JSONValue) {
            name = metric["name"]?.string ?? ""
            unit = metric["unit"]?.string ?? ""
            description = metric["description"]?.string ?? ""
            inputType = metric["input_type"]?.string ?? "number"
            precision = Int(metric["precision"]?.number ?? (inputType == "integer" ? 0 : 2))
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
                "input_type": .string(inputType), "precision": .number(Double(inputType == "integer" ? 0 : precision)),
                "default_value": number(defaultValue), "higher_is_better": higherIsBetter.map(JSONValue.bool) ?? .null,
                "predefined_values": values.isEmpty ? .null : .array(values.map(JSONValue.number)),
                "min_value": number(min), "max_value": number(max),
                "description": description.trimmingCharacters(in: .whitespaces).isEmpty ? .null : .string(description.trimmingCharacters(in: .whitespaces)),
            ]
        }
    }

    var body: some View {
        WebModal(title: "Manage Metrics",
                 primary: editing != nil ? "Save Changes" : "Create Metric",
                 secondaryTitle: "Close",
                 primaryVariant: .success,
                 primaryDisabled: form.name.trimmingCharacters(in: .whitespaces).isEmpty || form.unit.trimmingCharacters(in: .whitespaces).isEmpty,
                 working: working, error: error, usesModalBody: false, primaryAction: save) {
            VStack(alignment: .leading, spacing: 0) {
                listSection
                Rectangle().fill(Palette.border).frame(height: 1)
                formSection
            }
        }
        .task { await model.metrics.load() }
        .fgModal(isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            if let metric = deleting {
                let count = Int(metric["activity_count"]?.number ?? 0)
                let name = metric["name"]?.string ?? ""
                DeleteConfirmView(title: "Delete Metric",
                                  message: count > 0
                                    ? "\"\(name)\" is used by \(count) \(count == 1 ? "activity" : "activities"). Deleting it will remove it from those activities. This cannot be undone."
                                    : "Are you sure you want to delete \"\(name)\"?",
                                  confirmText: "Delete Metric") {
                    do {
                        error = nil
                        try await model.delete(metric: metric["id"]?.string ?? "")
                        if editing?["id"]?.string == metric["id"]?.string { resetForm() }
                        deleting = nil
                        return true
                    } catch {
                        self.error = OnlineAction.message(error)
                        return false
                    }
                }
            }
        }
    }

    private var listSection: some View {
        VStack(alignment: .leading, spacing: Web.fieldGap) {
            Text("METRICS")
                .font(Metric.font(size: Web.headingSize, weight: .bold))
                .tracking(Web.headingTracking)
                .foregroundStyle(Palette.textSecondary)
            if model.metricList.isEmpty {
                Text("No metrics yet. Create one to get started.")
                    .font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                    .padding(.vertical, Metric.spacing("md"))
            } else {
                VStack(spacing: Metric.spacing("xs")) {
                    ForEach(model.metricList, id: \.self) { metric in
                        let selected = editing?["id"]?.string == metric["id"]?.string
                        Button {
                            editing = metric
                            copyingFrom = nil
                            form = MetricForm(metric)
                        } label: {
                            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                                HStack {
                                    Text(metric["name"]?.string ?? "").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                                    if metric["is_multiplicative"]?.bool != false { FGBadge("×") }
                                    if metric["is_additive"]?.bool != false { FGBadge("+") }
                                    Spacer()
                                    Button("Copy") { editing = nil; copyingFrom = metric["name"]?.string; form = MetricForm(metric) }
                                        .font(Metric.font("sm")).foregroundStyle(Palette.brand)
                                    Button("Delete") { deleting = metric }
                                        .font(Metric.font("sm")).foregroundStyle(Palette.danger)
                                }
                                Text(metric["unit"]?.string ?? "").font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                            }
                            .padding(.vertical, Web.rowPaddingV).padding(.horizontal, Web.rowPaddingH)
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(selected ? Palette.success : Palette.border, lineWidth: 1))
                        }
                        .buttonStyle(BareButtonStyle())
                    }
                }
            }
        }
        .padding(Web.sectionPadding)
    }

    private var formSection: some View {
        VStack(alignment: .leading, spacing: Web.fieldGap) {
            Text(editing != nil ? "EDIT METRIC" : copyingFrom != nil ? "CREATE METRIC (Copy of \(copyingFrom!))" : "CREATE METRIC")
                .font(Metric.font(size: Web.headingSize, weight: .bold))
                .tracking(Web.headingTracking)
                .foregroundStyle(Palette.textSecondary)
            FGTextField("Name *", text: $form.name, placeholder: "Reps, Weight, Distance...")
            FGTextField("Unit *", text: $form.unit, placeholder: "reps, lbs, km...")
            FGSelect(label: "Input type",
                     options: [("number", "Number (decimal)"), ("integer", "Integer (whole)"), ("duration", "Duration (MM:SS)")],
                     selection: Binding(get: { form.inputType }, set: { next in
                         form.inputType = next
                         form.precision = next == "number" ? 2 : 0
                     }))
            FGSelect(label: "Precision",
                     options: (0...6).map { ($0, "\($0) decimal \($0 == 1 ? "place" : "places")") },
                     selection: $form.precision)
            Text("Controls decimal places shown and accepted. Integer metrics always use 0.")
                .font(Metric.font(size: Web.hintSize)).foregroundStyle(Palette.textSecondary)
            Toggle(isOn: $form.multiplicative) {
                Text("Multiplicative  Can be multiplied with other multiplicative metrics (e.g. Reps × Weight = Volume)")
            }.toggleStyle(.fgCheckbox)
            Toggle(isOn: $form.additive) {
                Text("Additive  Values sum across sets/sessions (e.g. total reps). Uncheck for metrics like 1RM.")
            }.toggleStyle(.fgCheckbox)
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                Text("Trend direction").font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.textSecondary)
                FlowLayout(spacing: Metric.spacing("lg"), lineSpacing: Metric.spacing("xs")) {
                    Toggle("Neutral", isOn: Binding(get: { form.higherIsBetter == nil }, set: { if $0 { form.higherIsBetter = nil } })).toggleStyle(.fgRadio)
                    Toggle("Higher is better", isOn: Binding(get: { form.higherIsBetter == true }, set: { if $0 { form.higherIsBetter = true } })).toggleStyle(.fgRadio)
                    Toggle("Lower is better", isOn: Binding(get: { form.higherIsBetter == false }, set: { if $0 { form.higherIsBetter = false } })).toggleStyle(.fgRadio)
                }
            }
            FGTextField("Default value", text: $form.defaultValue, placeholder: "Pre-fill session input")
            FGTextField("Predefined values", text: $form.predefined, placeholder: "5, 8, 10, 12, 15")
            Text("Comma-separated numbers. When set, session inputs only allow these values.")
                .font(Metric.font(size: Web.hintSize)).foregroundStyle(Palette.textSecondary)
            FGTextField("Min value", text: $form.min, placeholder: "Optional")
            FGTextField("Max value", text: $form.max, placeholder: "Optional")
            FGTextField("Description", text: $form.description, placeholder: "Optional notes shown as a tooltip in the activity builder", axis: .vertical)
            if editing != nil || copyingFrom != nil {
                Button(editing != nil ? "Cancel Edit" : "Cancel Copy") { resetForm() }
                    .buttonStyle(.fg(.secondary, size: .sm))
            }
        }
        .padding(Web.sectionPadding)
    }

    private func resetForm() {
        editing = nil
        copyingFrom = nil
        form = MetricForm()
        error = nil
    }

    private func save() {
        working = true
        Task {
            do {
                try await model.save(metric: editing?["id"]?.string, form.payload(editing))
                resetForm()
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

/// ManageActivityTagsModal: editor card first on phones, then the searchable catalog by family.
/// @web modals/ManageActivityTagsModal
struct ManageTagsSheet: View {
    let model: ActivitiesModel
    @State private var search = ""
    @State private var statusFilter = "active"
    @State private var activityFilter = "all"
    @State private var usageFilter = "all"
    @State private var draft = Draft()
    @State private var error: String?
    @State private var working = false
    @State private var deletingFamily: JSONValue?
    @State private var archivingTag: JSONValue?
    @Environment(AppModel.self) private var app

    /// ManageActivityTagsModal.module.css metrics.
    private enum Web {
        static let layoutGap: CGFloat = 24
        static let editorPadding: CGFloat = 24
        static let editorGap: CGFloat = 14
        static let colorHeight: CGFloat = 38
        static let swatchSize: CGFloat = 12
    }

    struct Draft {
        var tag: JSONValue?
        var family: JSONValue?
        var isFamily = false
        var name = ""
        var color = "#64748B"
        var familyId = ""
        var singleSelect = false
    }

    private var families: [JSONValue] {
        (model.tags.value?["families"]?.array ?? []).sorted { ($0["sort_order"]?.number ?? 0) < ($1["sort_order"]?.number ?? 0) }
    }

    private var tags: [JSONValue] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        return (model.tags.value?["tags"]?.array ?? []).filter { tag in
            let archived = tag["archived_at"]?.string != nil || tag["is_archived"]?.bool == true
            let statusMatches = statusFilter == "all" || (statusFilter == "archived") == archived
            let usage = Int(tag["usage_count"]?.number ?? tag["instance_count"]?.number ?? 0)
            let usageMatches = usageFilter == "all" || (usageFilter == "used" ? usage > 0 : usage == 0)
            return statusMatches && usageMatches && (query.isEmpty || (tag["name"]?.string ?? "").lowercased().contains(query))
        }
    }

    var body: some View {
        WebModal(title: "Manage Activity Tags", error: error) {
            VStack(alignment: .leading, spacing: Web.layoutGap) {
                editorCard
                catalogSection
            }
        }
        .task { await model.tags.load() }
        .fgModal(isPresented: Binding(get: { deletingFamily != nil }, set: { if !$0 { deletingFamily = nil } })) {
            if let family = deletingFamily {
                DeleteConfirmView(title: "Delete tag family?",
                                  message: "Delete the tag family \"\(family["name"]?.string ?? "")\"? Its tags are kept and move to Other tags.",
                                  confirmText: "Delete tag family") {
                    do {
                        error = nil
                        try await model.delete(family: family)
                        deletingFamily = nil
                        return true
                    } catch {
                        self.error = OnlineAction.message(error)
                        return false
                    }
                }
            }
        }
        .fgModal(isPresented: Binding(get: { archivingTag != nil }, set: { if !$0 { archivingTag = nil } })) {
            if let tag = archivingTag {
                DeleteConfirmView(title: "Archive tag?",
                                  message: "Archive \"\(tag["name"]?.string ?? "")\"? Existing history keeps the tag, but it cannot be newly assigned. Its name stays reserved until you restore or delete it.",
                                  confirmText: "Archive tag") {
                    do {
                        error = nil
                        try await model.setArchived(tag: tag, true)
                        archivingTag = nil
                        return true
                    } catch {
                        self.error = OnlineAction.message(error)
                        return false
                    }
                }
            }
        }
    }

    private var editorCard: some View {
        VStack(alignment: .leading, spacing: Web.editorGap) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                    Text(draft.isFamily ? (draft.family == nil ? "Create a tag family" : "Edit tag family")
                         : (draft.tag == nil ? "Create a tag" : "Edit tag"))
                        .font(Metric.font("md", weight: .bold)).foregroundStyle(Palette.textPrimary)
                    Text(draft.isFamily ? "Tags in a tag family appear together, in order, in every tag picker."
                         : "Names and colors update everywhere this tag appears.")
                        .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                }
                Spacer(minLength: 0)
                if draft.isFamily || draft.tag != nil {
                    Button("Cancel") { draft = Draft(); error = nil }.buttonStyle(.fg(.secondary, size: .sm))
                }
            }
            FGTextField("Name", text: $draft.name, placeholder: draft.isFamily ? "e.g. Grip, Intensity, Surface" : "")
            if draft.isFamily {
                Toggle("Single select — an activity or set can have only one tag from this family.", isOn: $draft.singleSelect)
                    .toggleStyle(.fgCheckbox)
                Button(draft.family == nil ? "Create tag family" : "Save tag family", action: save)
                    .buttonStyle(.fg(.primary, fullWidth: true))
                    .disabled(working || draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
            } else {
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    Text("Color").font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    ColorPicker("", selection: Binding(
                        get: { Color(hex: draft.color) },
                        set: { draft.color = $0.hexString ?? draft.color }
                    ), supportsOpacity: false)
                    .labelsHidden()
                    .frame(maxWidth: .infinity, minHeight: Web.colorHeight)
                    .background(Color(hex: draft.color), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    .padding(Metric.spacing("2xs"))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                }
                FGSelect(label: "Tag family",
                         options: [("", "No tag family (Other tags)")] + families.compactMap { family in
                             family["id"]?.string.map { ($0, family["name"]?.string ?? "") }
                         },
                         selection: $draft.familyId)
                Button(draft.tag == nil ? "Create tag" : "Save changes", action: save)
                    .buttonStyle(.fg(.primary, fullWidth: true))
                    .disabled(working || draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(Web.editorPadding)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
    }

    private var catalogSection: some View {
        let activeCount = (model.tags.value?["tags"]?.array ?? []).filter { $0["archived_at"]?.string == nil && $0["is_archived"]?.bool != true }.count
        return VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                Text("\(activeCount) tag\(activeCount == 1 ? "" : "s") · \(families.count) tag famil\(families.count == 1 ? "y" : "ies")")
                    .font(Metric.font("md", weight: .bold)).foregroundStyle(Palette.textPrimary)
                Text("Any tag can be used on any activity. Tag families group tags in pickers.")
                    .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            }
            HStack(spacing: Metric.spacing("sm")) {
                Button("New tag family") { draft = Draft(isFamily: true) }.buttonStyle(.fg(.secondary, size: .sm))
                Button("New tag") { draft = Draft() }.buttonStyle(.fg(.primary, size: .sm))
            }
            VStack(spacing: Metric.spacing("sm")) {
                FGTextField(text: $search, placeholder: "Search tags and activities")
                FGSelect(label: nil, options: [("active", "Active"), ("archived", "Archived"), ("all", "All status")], selection: $statusFilter)
                FGSelect(label: nil, options: [("all", "Used on any activity")] + model.activities.compactMap { a in
                    a["id"]?.string.map { ($0, a["name"]?.string ?? "") }
                }, selection: $activityFilter)
                FGSelect(label: nil, options: [("all", "All usage"), ("used", "Used"), ("unused", "Unused")], selection: $usageFilter)
            }
            let grouped = families.map { family in (family as JSONValue?, tags.filter { $0["family_id"]?.string == family["id"]?.string }) }
            let familyIds = Set(families.compactMap { $0["id"]?.string })
            let other = tags.filter { !familyIds.contains($0["family_id"]?.string ?? "") }
            if tags.isEmpty && families.isEmpty {
                Text("No tags yet. Create one, or add tags from any activity in a session.")
                    .font(Metric.font("sm")).foregroundStyle(Palette.textMuted).padding(Metric.spacing("lg"))
            } else {
                ForEach(Array((grouped + [(nil, other)]).enumerated()), id: \.offset) { _, entry in
                    let (family, rows) = entry
                    if family != nil || !rows.isEmpty {
                        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                            HStack {
                                Text((family?["name"]?.string ?? (families.isEmpty ? "Tags" : "Other tags")).uppercased())
                                    .font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textSecondary)
                                if family?["single_select"]?.bool == true { FGBadge("Single select", size: .sm) }
                                Spacer()
                                if let family {
                                    Button("Edit") {
                                        draft = Draft(family: family, isFamily: true, name: family["name"]?.string ?? "",
                                                      singleSelect: family["single_select"]?.bool ?? false)
                                    }
                                    .font(Metric.font("xs")).foregroundStyle(Palette.brand)
                                    Button("Delete") { deletingFamily = family }
                                        .font(Metric.font("xs")).foregroundStyle(Palette.danger)
                                }
                            }
                            ForEach(Array(rows.enumerated()), id: \.offset) { idx, tag in
                                tagRow(tag, idx: idx, rows: rows)
                            }
                        }
                    }
                }
            }
        }
    }

    private func tagRow(_ tag: JSONValue, idx: Int, rows: [JSONValue]) -> some View {
        let archived = tag["archived_at"]?.string != nil || tag["is_archived"]?.bool == true
        let tagId = tag["id"]?.string ?? ""
        let usage = Int(tag["usage_count"]?.number ?? tag["instance_count"]?.number ?? 0)
        return HStack(spacing: Metric.spacing("sm")) {
            Circle().fill(Color(hex: tag["color"]?.string ?? "#64748B")).frame(width: Web.swatchSize, height: Web.swatchSize)
            Button {
                draft = Draft(tag: tag, name: tag["name"]?.string ?? "", color: tag["color"]?.string ?? "#64748B",
                              familyId: tag["family_id"]?.string ?? "")
            } label: {
                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                    Text(tag["name"]?.string ?? "").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    Text(usage > 0 ? "Used \(usage) time\(usage == 1 ? "" : "s")" : "Not used yet")
                        .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(BareButtonStyle())
            Menu {
                Button("Edit") {
                    draft = Draft(tag: tag, name: tag["name"]?.string ?? "", color: tag["color"]?.string ?? "#64748B",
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
                let others = tags.filter { ($0["id"]?.string ?? "") != tagId }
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
                if archived {
                    Button("Restore") { run { try await model.setArchived(tag: tag, false) } }
                } else {
                    Button("Archive") { archivingTag = tag }
                }
            } label: { Image(systemName: "ellipsis").foregroundStyle(Palette.textSecondary).frame(width: 32, height: 28) }
        }
        .padding(Metric.spacing("md"))
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
        .opacity(archived ? 0.65 : 1)
    }

    private func save() {
        working = true
        Task {
            do {
                if draft.isFamily {
                    try await model.save(family: draft.family, name: draft.name, singleSelect: draft.singleSelect)
                } else {
                    try await model.save(tag: draft.tag, name: draft.name, color: draft.color, familyId: draft.familyId.isEmpty ? nil : draft.familyId)
                }
                self.draft = Draft()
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
