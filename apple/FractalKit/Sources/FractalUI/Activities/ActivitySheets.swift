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
/// @web activityBuilder/ActivityBuilderForm
/// @web activityBuilder/ActivityAssociationsField
/// @web activityBuilder/ActivityMetricsSection
struct ActivityBuilderSheet: View {
    let model: ActivitiesModel
    let editing: JSONValue?
    let seed: JSONValue?
    let copy: Bool
    /// The activity just made (or copied), for the form it was made from.
    var onCreated: ((JSONValue) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var draft = ActivityDraft()
    @State private var error: String?
    @State private var working = false
    @State private var pickingGoals = false
    @State private var creatingGroup = false
    @State private var creatorMetricIndex: Int?
    @State private var newMetricName = ""
    @State private var newMetricUnit = ""
    @State private var newMetricType = "number"
    @State private var newMetricMult = true
    @State private var newMetricAdd = true
    @State private var newMetricHigher = true
    @State private var creatingMetric = false
    @State private var removing: [String] = []

    /// Sizes the web renders from atoms and ActivityMetricsSection.module.css (ActivityBuilder.module.css
    /// rules come from WebCSS.ActivityBuilder).
    private enum Web {
        static let removeButtonWidth: CGFloat = 32 // web: client/src/components/activityBuilder/ActivityMetricsSection.module.css .inlineBlock2
        static let removeButtonHeight: CGFloat = 38 // web: client/src/components/atoms/Button.module.css .button min-height
        static let removeIconSize: CGFloat = 14 // web: client/src/components/activityBuilder/ActivityMetricsSection.jsx CloseIcon
        static let goalIconSize: CGFloat = 12 // web: client/src/components/activityBuilder/ActivityAssociationsField.jsx GoalIcon
        static let summaryItemGap: CGFloat = 6 // web: client/src/components/ActivityBuilder.module.css .summaryItem
        static let summaryTracking: CGFloat = 0.5 // web: client/src/components/ActivityBuilder.module.css .summaryLabel
        static let metaGap: CGFloat = 6 // web: client/src/components/activityBuilder/ActivityMetricsSection.module.css .metricMeta
        static let badgePadX: CGFloat = 6 // web: client/src/components/activityBuilder/ActivityMetricsSection.module.css .metaBadge
        static let badgeTintPct: Double = 15 // web: client/src/components/activityBuilder/ActivityMetricsSection.module.css .metaBadge
        static let progressPadX: CGFloat = 10 // web: client/src/components/activityBuilder/ActivityMetricsSection.module.css .progressTrackingSection
        static let progressRadius: CGFloat = 6 // web: client/src/components/activityBuilder/ActivityMetricsSection.module.css .progressTrackingSection
        static let progressBgPct: Double = 5 // web: client/src/components/activityBuilder/ActivityMetricsSection.module.css .progressTrackingSection
        static let progressBorderPct: Double = 20 // web: client/src/components/activityBuilder/ActivityMetricsSection.module.css .progressTrackingSection
        static let progressControlsGap: CGFloat = 18 // web: client/src/components/activityBuilder/ActivityMetricsSection.module.css .progressTrackingControls
        static let creatorPad: CGFloat = 10 // web: client/src/components/activityBuilder/ActivityMetricsSection.module.css .inlineCreator
        static let creatorDash: CGFloat = 4 // web: client/src/components/activityBuilder/ActivityMetricsSection.module.css .inlineCreator dashed border
        static let hairline: CGFloat = 1 // web: client/src/components/ActivityBuilder.module.css .metricCard border
    }

    private var title: String {
        let action = editing == nil ? "Create Activity" : "Edit Activity"
        let name = draft.name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? action : "\(action): \(name)"
    }

    var body: some View {
        WebModal(title: title, primary: editing == nil ? "Create Activity" : "Save Activity",
                 primaryDisabled: false, working: working, footerFill: true, error: error,
                 pinFooter: true, primaryAction: submit) {
            VStack(alignment: .leading, spacing: WebCSS.ActivityBuilder.formGrid.gap) {
                FGTextField("Activity Name", text: $draft.name, placeholder: "e.g. Scale Practice")
                    .padding(.bottom, Metric.spacing("sm"))
                FGTextField("Description", text: $draft.description, placeholder: "Optional description", axis: .vertical, rows: 4)
                    .padding(.bottom, Metric.spacing("sm"))
                FGSelect(label: "Activity Group",
                         options: [("", "(No Group)")] + model.groupChoices.map { ($0.id, $0.label) } + [("__create__", "+ Create new activity group…")],
                         selection: groupBinding)
                    .padding(.bottom, Metric.spacing("sm"))

                associatedGoalsSection

                FlowLayout(spacing: WebCSS.ActivityBuilder.flagsContainer.gap, lineSpacing: WebCSS.ActivityBuilder.flagsContainer.gap) {
                    Toggle("Track Sets", isOn: $draft.hasSets).toggleStyle(.fgCheckbox)
                    Toggle("Track Splits", isOn: $draft.hasSplits).toggleStyle(.fgCheckbox)
                    Toggle("Enable Metrics", isOn: Binding(get: { draft.hasMetrics }, set: { draft.setHasMetrics($0) })).toggleStyle(.fgCheckbox)
                    if draft.hasMetrics { Toggle("Track Progress", isOn: $draft.trackProgress).toggleStyle(.fgCheckbox) }
                }

                if draft.hasMetrics && draft.trackProgress {
                    FGSelect(label: "Delta display (overrides root setting)",
                             options: [("", "Inherit from root"), ("percent", "Percent (▲12%)"), ("absolute", "Absolute (+5)")],
                             selection: Binding(get: { draft.deltaDisplayMode ?? "" }, set: { draft.deltaDisplayMode = $0.isEmpty ? nil : $0 }))
                        .padding(.bottom, Metric.spacing("sm"))
                }
                if draft.hasSplits { splits }
                if draft.hasMetrics { metrics }
            }
        }
        .onAppear {
            if let seed { draft = ActivityDraft(seed, copy: copy) }
        }
        .accessibilityHidden(pickingGoals || creatingGroup)
        .fgModal(isPresented: $pickingGoals) {
            FGGoalPickerModal(variant: .associate, title: "Associate \"\(draft.name)\"",
                              options: model.goalOptions, levels: model.goalLevels, initial: draft.goalIds,
                              showAncestorControls: false, showClear: false, requireChange: true,
                              confirmLabelForCount: { $0 > 0 ? "Associate \($0) \($0 == 1 ? "Goal" : "Goals")" : "Save Associations" },
                              apply: { draft.goalIds = $0 }, close: { pickingGoals = false })
        }
        .fgModal(isPresented: $creatingGroup) {
            GroupBuilderSheet(model: model, editing: nil)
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

    private var associatedGoalsSection: some View {
        let summary = model.goalAssociationSummary(for: draft.goalIds)
        return VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            HStack {
                FGText("Associated Goals (\(draft.goalIds.count))", size: .xs, tone: .secondary, weight: .semibold)
                Spacer()
                Button { pickingGoals = true } label: {
                    FGText("Select Goals", size: .sm, tone: .brand, weight: .medium)
                }
                .buttonStyle(.fg(.ghost, size: .sm))
            }
            if !summary.isEmpty {
                HStack(alignment: .top, spacing: .zero) {
                    ForEach(summary, id: \.type) { item in
                        let stub: JSONValue = ["type": .string(item.type)]
                        let colorHex = model.goalLevels.color(for: stub, dark: colorScheme == .dark)
                        let secondaryHex = model.goalLevels.secondaryColor(for: stub, dark: colorScheme == .dark)
                        let parts = [item.direct > 0 ? "\(item.direct) direct" : nil,
                                     item.inherited > 0 ? "\(item.inherited) inherited" : nil].compactMap { $0 }
                        HStack(alignment: .top, spacing: Web.summaryItemGap) {
                            GoalIcon(shape: model.goalLevels.icon(for: stub), color: Color(hex: colorHex),
                                     secondaryColor: Color(hex: secondaryHex), isSmart: false, size: Web.goalIconSize)
                            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                                Text(item.label.uppercased())
                                    .font(Metric.font("2xs", weight: .semibold))
                                    .tracking(Web.summaryTracking)
                                    .foregroundStyle(Color(hex: colorHex))
                                FGText(parts.joined(separator: ", "), size: .xxs, tone: .secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.top, Metric.spacing("sm"))
            }
            FGText("Goals with associated activities meet the SMART \"Achievable\" criterion", size: .xxs, tone: .muted)
                .padding(.top, Metric.spacing("xs"))
        }
    }

    /// Choosing a group adds the goals it's linked to; "__create__" opens the group builder.
    private var groupBinding: Binding<String> {
        Binding(get: { draft.groupId }, set: { id in
            if id == "__create__" { creatingGroup = true; return }
            draft.groupId = id
            let linked = model.groups.first { $0["id"]?.string == id }?["associated_goal_ids"]?.array?.compactMap(\.string) ?? []
            draft.goalIds = Array(NSOrderedSet(array: draft.goalIds + linked)) as? [String] ?? draft.goalIds
        })
    }

    private var metrics: some View {
        let options: [(String, String)] = [("", "— Select a metric —")]
            + model.metricList.compactMap { m in m["id"]?.string.map { ($0, "\(m["name"]?.string ?? "") (\(m["unit"]?.string ?? ""))") } }
            + [("__create__", "+ Create new metric…")]

        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            FGText("Metrics (Max 3)", size: .xs, tone: .secondary, weight: .semibold)
            ForEach(Array(draft.metrics.indices), id: \.self) { index in
                let metric = draft.metrics[index]
                let linked = metric.fractalMetricId.flatMap { fid in model.metricList.first { $0["id"]?.string == fid } }
                let metricTracksProgress = metric.trackProgress
                VStack(alignment: .leading, spacing: Web.metaGap) {
                    HStack(spacing: Metric.spacing("sm")) {
                        FGSelect(label: nil, options: options, selection: metricSelectionBinding(for: index))
                            .accessibilityLabel("Metric \(index + 1)")
                        if draft.metrics.count > 1 {
                            Button {
                                if creatorMetricIndex == index { creatorMetricIndex = nil }
                                draft.metrics.remove(at: index)
                                Haptics.remove()
                            } label: {
                                FGIcon(WebIcons.close, size: Web.removeIconSize)
                                    .foregroundStyle(Palette.danger)
                                    .frame(width: Web.removeButtonWidth, height: Web.removeButtonHeight)
                            }
                            .buttonStyle(BareButtonStyle())
                            .accessibilityLabel("Remove metric")
                        }
                    }

                    if creatorMetricIndex == index {
                        inlineMetricCreator(for: index)
                    }

                    if let linked {
                        metricMetaBadges(linked)
                    }

                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        FlowLayout(spacing: Web.progressControlsGap, lineSpacing: Metric.spacing("xs")) {
                            Toggle("Track Progress", isOn: Binding(get: { draft.metrics[index].trackProgress },
                                                                   set: { draft.setMetricProgress(index, $0) }))
                                .toggleStyle(.fgCheckbox)
                                .padding(.leading, Metric.spacing("xs"))
                            if draft.hasSets {
                                Toggle("Best Set Metric", isOn: Binding(get: { draft.metrics[index].isBestSet },
                                                                        set: { draft.setBestSet(index, $0) }))
                                    .toggleStyle(.fgCheckbox)
                                    .padding(.leading, Metric.spacing("xs"))
                            }
                        }
                        if !metricTracksProgress {
                            FGText("Progress comparisons disabled for this metric", size: .xxs, tone: .muted).italic()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, Metric.spacing("sm")).padding(.horizontal, Web.progressPadX)
                    .background(ColorMix("color-brand-primary", Web.progressBgPct, "transparent"),
                                in: RoundedRectangle(cornerRadius: Web.progressRadius))
                    .overlay(RoundedRectangle(cornerRadius: Web.progressRadius)
                        .strokeBorder(ColorMix("color-brand-primary", Web.progressBorderPct, "transparent"), lineWidth: Web.hairline))
                    .padding(.top, Metric.spacing("sm"))
                }
                .padding(WebCSS.ActivityBuilder.metricCard.padding)
                .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: WebCSS.ActivityBuilder.metricCard.borderRadius))
                .overlay(RoundedRectangle(cornerRadius: WebCSS.ActivityBuilder.metricCard.borderRadius).strokeBorder(Palette.border, lineWidth: Web.hairline))
            }
            if draft.metrics.count < ActivityDraft.maxMetrics {
                Button("+ Add Metric") { draft.metrics.append(.init()); Haptics.add() }
                    .buttonStyle(.fg(.secondary, size: .sm))
            }
        }
    }

    private func metricSelectionBinding(for index: Int) -> Binding<String> {
        Binding(
            get: { draft.metrics[index].fractalMetricId ?? "" },
            set: { selectedId in
                if selectedId == "__create__" {
                    creatorMetricIndex = index
                    newMetricName = ""
                    newMetricUnit = ""
                    newMetricType = "number"
                    newMetricMult = true
                    newMetricAdd = true
                    newMetricHigher = true
                    return
                }
                if creatorMetricIndex == index { creatorMetricIndex = nil }
                guard let chosen = model.metricList.first(where: { $0["id"]?.string == selectedId }) else { return }
                draft.metrics[index].fractalMetricId = chosen["id"]?.string
                draft.metrics[index].name = chosen["name"]?.string ?? ""
                draft.metrics[index].unit = chosen["unit"]?.string ?? ""
                draft.metrics[index].multiplicative = chosen["is_multiplicative"]?.bool ?? true
            }
        )
    }

    private func metricMetaBadges(_ linked: JSONValue) -> some View {
        let inputType = linked["input_type"]?.string ?? "number"
        let desc = linked["description"]?.string ?? ""
        return FlowLayout(spacing: Web.metaGap, lineSpacing: Web.metaGap) {
            if linked["is_multiplicative"]?.bool == true {
                metaBadge("Multiplicative", tone: .danger, colorToken: "color-brand-danger")
            }
            if linked["is_additive"]?.bool == true {
                metaBadge("Additive", tone: .brand, colorToken: "color-brand-primary")
            }
            metaBadge(linked["higher_is_better"]?.bool == false ? "Lower is better" : "Higher is better",
                      tone: .brand, colorToken: "color-brand-primary")
            if inputType != "number" {
                metaBadge(inputType, tone: .brand, colorToken: "color-brand-primary")
            }
            if !desc.isEmpty {
                FGText(desc, size: .xs, tone: .secondary).italic()
            }
        }
    }

    private func metaBadge(_ label: String, tone: FGText.Tone, colorToken: ColorMix.Source) -> some View {
        FGText(label, size: .xxs, tone: tone, weight: .semibold)
            .padding(.vertical, Metric.spacing("2xs")).padding(.horizontal, Web.badgePadX)
            .background(ColorMix(colorToken, Web.badgeTintPct, "transparent"), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
    }

    private func inlineMetricCreator(for index: Int) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            FGTextField("Metric name", text: $newMetricName, placeholder: "e.g. Reps")
            FGTextField("Unit", text: $newMetricUnit, placeholder: "e.g. reps")
            FGSelect(label: "Data type",
                     options: [("integer", "Integer"), ("number", "Decimal"), ("duration", "Duration")],
                     selection: $newMetricType)
            FlowLayout(spacing: Metric.spacing("md"), lineSpacing: Metric.spacing("xs")) {
                Toggle("Multiplicative", isOn: $newMetricMult).toggleStyle(.fgCheckbox)
                Toggle("Additive", isOn: $newMetricAdd).toggleStyle(.fgCheckbox)
                Toggle("Higher is better", isOn: $newMetricHigher).toggleStyle(.fgCheckbox)
            }
            HStack(spacing: Metric.spacing("sm")) {
                Spacer(minLength: 0)
                Button("Cancel") { creatorMetricIndex = nil }
                    .buttonStyle(.fg(.secondary, size: .sm))
                    .disabled(creatingMetric)
                Button(creatingMetric ? "Creating…" : "Create Metric") { createInlineMetric(for: index) }
                    .buttonStyle(.fg(.success, size: .sm))
                    .disabled(newMetricName.trimmingCharacters(in: .whitespaces).isEmpty
                              || newMetricUnit.trimmingCharacters(in: .whitespaces).isEmpty
                              || creatingMetric)
            }
        }
        .padding(Web.creatorPad)
        .background(ThemeColor("color-bg-hover"), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md"))
            .strokeBorder(Palette.border, style: StrokeStyle(lineWidth: Web.hairline, dash: [Web.creatorDash])))
    }

    private func createInlineMetric(for index: Int) {
        let name = newMetricName.trimmingCharacters(in: .whitespaces)
        let unit = newMetricUnit.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !unit.isEmpty, !creatingMetric else { return }
        creatingMetric = true
        let body: JSONValue = [
            "name": .string(name),
            "unit": .string(unit),
            "input_type": .string(newMetricType),
            "is_multiplicative": .bool(newMetricMult),
            "is_additive": .bool(newMetricAdd),
            "higher_is_better": .bool(newMetricHigher),
        ]
        Task {
            do {
                if let created = try await model.save(metric: nil, body), draft.metrics.indices.contains(index) {
                    Haptics.add()
                    draft.metrics[index].fractalMetricId = created["id"]?.string
                    draft.metrics[index].name = created["name"]?.string ?? name
                    draft.metrics[index].unit = created["unit"]?.string ?? unit
                    draft.metrics[index].multiplicative = created["is_multiplicative"]?.bool ?? newMetricMult
                }
                creatorMetricIndex = nil
            } catch {
                self.error = OnlineAction.message(error)
            }
            creatingMetric = false
        }
    }

    private var splits: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack {
                Text("Splits").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                Spacer()
                if draft.splits.count < ActivityDraft.maxSplits {
                    Button("+ Add Split") { draft.splits.append(.init(name: "Split #\(draft.splits.count + 1)")); Haptics.add() }
                        .font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.brand)
                }
            }
            ForEach(Array(draft.splits.indices), id: \.self) { index in
                HStack(spacing: Metric.spacing("sm")) {
                    FGTextField(text: $draft.splits[index].name, placeholder: "Split name")
                    if draft.splits.count > 2 {
                        Button { draft.splits.remove(at: index); Haptics.remove() } label: {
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
                let saved = try await model.save(activity: editing?["id"]?.string, draft)
                if editing == nil, let saved { onCreated?(saved) }
                Haptics.add()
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
                Haptics.add()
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
                        Button("↑") { slots.swapAt(index, index - 1); Haptics.tick() }.buttonStyle(.fg(.secondary, size: .sm)).disabled(index == 0)
                            .accessibilityLabel("Move activity up")
                        Button("↓") { slots.swapAt(index, index + 1); Haptics.tick() }.buttonStyle(.fg(.secondary, size: .sm)).disabled(index == slots.count - 1)
                            .accessibilityLabel("Move activity down")
                        Button { slots.remove(at: index); Haptics.remove() } label: {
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
        // Its own modal over the builder (web: ActivityPickerModal opens over CircuitBuilderModal).
        .fgModal(isPresented: $picking, presentation: .card, maxHeightShare: FGActivityPickerModal.maxHeightShare) {
            FGActivityPickerModal(activities: model.activities, groups: model.groups, initial: [], apply: { ids in
                for id in ids where slots.count < Self.maxSlots { slots.append(["activity_definition_id": .string(id)]) }
                if !ids.isEmpty { Haptics.add() }
            }, close: { picking = false }, title: "Select an activity", allowGroupSelection: false)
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
                Haptics.add()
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
    @State private var tab = "list"
    @State private var form = MetricForm()
    @State private var deleting: JSONValue?
    @State private var error: String?
    @State private var working = false

    /// ManageMetricsModal.module.css metrics.
    private enum Web {
        static let headingSize: CGFloat = 14 // web: client/src/components/modals/ManageMetricsModal.module.css .sectionHeading
        static let headingTracking: CGFloat = 0.7
        static let fieldGap: CGFloat = 12
        static let rowPaddingV: CGFloat = 10
        static let rowPaddingH: CGFloat = 12
        static let hintSize: CGFloat = 11
        static let nameGap: CGFloat = 6 // web: client/src/components/modals/ManageMetricsModal.module.css .metricNameRow
        static let badgePadX: CGFloat = 6 // web: client/src/components/modals/ManageMetricsModal.module.css .badge
        static let badgeFill: Double = 0.15 // web: client/src/components/modals/ManageMetricsModal.module.css .badge (brand 15%)
        static let actionButtonSize: CGFloat = 28 // web: client/src/components/modals/ManageMetricsModal.module.css .rowActionButton
        static let actionIconSize: CGFloat = 13 // web: client/src/components/modals/ManageMetricsModal.jsx CopyIcon/TrashIcon
        static let hairline: CGFloat = 1 // web: client/src/components/modals/ManageMetricsModal.module.css .mobileTabs border
        static let copyIcon = LineIcon(size: 16, strokeWidth: 2, round: true, paths: [
            .init("M11 9h9a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-9a2 2 0 0 1-2-2v-9a2 2 0 0 1 2-2z"),
            .init("M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"),
        ]) // web: client/src/components/atoms/AppIcons.jsx CopyIcon
    }

    private func toggleText(_ name: String, hint: String) -> some View {
        HStack(alignment: .top, spacing: Metric.spacing("sm")) {
            FGText(name, size: .sm).fixedSize()
            FGText(hint, size: .xs, tone: .secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// ManageMetricsModal's MetricBadge: a small brand tag (×, +, or an input type).
    private func badge(_ label: String) -> some View {
        FGText(label, size: .xxs, tone: .brand, weight: .semibold)
            .padding(.vertical, Metric.spacing("2xs")).padding(.horizontal, Web.badgePadX)
            .background(Palette.brand.opacity(Web.badgeFill), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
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
                 primary: tab == "editor" ? (editing != nil ? "Save Changes" : "Create Metric") : nil,
                 secondaryTitle: "Close",
                 primaryVariant: .success,
                 primaryDisabled: form.name.trimmingCharacters(in: .whitespaces).isEmpty || form.unit.trimmingCharacters(in: .whitespaces).isEmpty,
                 working: working, error: error, usesModalBody: false, pinFooter: true,
                 leadingActionTitle: tab == "editor" && (editing != nil || copyingFrom != nil) ? (editing != nil ? "Cancel Edit" : "Cancel Copy") : nil,
                 leadingAction: resetForm, primaryAction: save) {
            VStack(alignment: .leading, spacing: 0) {
                FGToggleTabs(items: [("list", "Metrics"), ("editor", "Metric Builder")], selection: $tab)
                    .padding(.vertical, Metric.spacing("sm")).padding(.horizontal, Metric.spacing("md"))
                Rectangle().fill(Palette.border).frame(height: Web.hairline)
                if tab == "list" {
                    listSection
                } else {
                    formSection
                }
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
                            tab = "editor"
                        } label: {
                            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                                // .metricTop: the name and its badges (× multiplicative, + additive, a non-number
                                // input type), then Copy and Delete icon buttons.
                                HStack(spacing: Metric.spacing("sm")) {
                                    FlowLayout(spacing: Web.nameGap, lineSpacing: Web.nameGap) {
                                        Text(metric["name"]?.string ?? "").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                                        if metric["is_multiplicative"]?.bool != false { badge("×") }
                                        if metric["is_additive"]?.bool != false { badge("+") }
                                        if let type = metric["input_type"]?.string, type != "number", type != "integer" { badge(type) }
                                    }
                                    Spacer(minLength: 0)
                                    HStack(spacing: Metric.spacing("xs")) {
                                        Button {
                                            editing = nil
                                            copyingFrom = metric["name"]?.string
                                            form = MetricForm(metric)
                                            tab = "editor"
                                        } label: {
                                            FGIcon(Web.copyIcon, size: Web.actionIconSize)
                                        }
                                        .buttonStyle(.fgIcon(.subtle, size: .sm, dimension: Web.actionButtonSize))
                                        .accessibilityLabel("Copy")
                                        Button { deleting = metric } label: {
                                            FGIcon(WebIcons.trash, size: Web.actionIconSize)
                                        }
                                        .buttonStyle(.fgIcon(.subtle, size: .sm, dimension: Web.actionButtonSize))
                                        .accessibilityLabel("Delete")
                                    }
                                }
                                // .metricBottom: the unit, and how many activities use it.
                                HStack(spacing: Metric.spacing("sm")) {
                                    Text(metric["unit"]?.string ?? "").font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                                    let used = Int(metric["activity_count"]?.number ?? 0)
                                    if used > 0 {
                                        FGText("\(used) \(used == 1 ? "activity" : "activities")", size: .xxs, tone: .secondary)
                                    }
                                }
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
        .padding(Metric.spacing("lg"))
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
            // .toggleRow: the box, its name, then the hint beside it, wrapping in its own column.
            Toggle(isOn: $form.multiplicative) {
                toggleText("Multiplicative", hint: "Can be multiplied with other multiplicative metrics (e.g. Reps × Weight = Volume)")
            }.toggleStyle(.fgCheckbox)
            Toggle(isOn: $form.additive) {
                toggleText("Additive", hint: "Values sum across sets/sessions (e.g. total reps). Uncheck for metrics like 1RM.")
            }.toggleStyle(.fgCheckbox)
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                Text("Trend direction").font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.textSecondary)
                // .radioRow: the three on one line, sm.
                FlowLayout(spacing: Metric.spacing("lg"), lineSpacing: Metric.spacing("xs")) {
                    Toggle(isOn: Binding(get: { form.higherIsBetter == nil }, set: { if $0 { form.higherIsBetter = nil } })) {
                        FGText("Neutral", size: .sm)
                    }.toggleStyle(.fgRadio)
                    Toggle(isOn: Binding(get: { form.higherIsBetter == true }, set: { if $0 { form.higherIsBetter = true } })) {
                        FGText("Higher is better", size: .sm)
                    }.toggleStyle(.fgRadio)
                    Toggle(isOn: Binding(get: { form.higherIsBetter == false }, set: { if $0 { form.higherIsBetter = false } })) {
                        FGText("Lower is better", size: .sm)
                    }.toggleStyle(.fgRadio)
                }
            }
            FGTextField("Default value", text: $form.defaultValue, placeholder: "Pre-fill session input")
            FGTextField("Predefined values", text: $form.predefined, placeholder: "5, 8, 10, 12, 15")
            Text("Comma-separated numbers. When set, session inputs only allow these values.")
                .font(Metric.font(size: Web.hintSize)).foregroundStyle(Palette.textSecondary)
            FGTextField("Min value", text: $form.min, placeholder: "Optional")
            FGTextField("Max value", text: $form.max, placeholder: "Optional")
            FGTextField("Description", text: $form.description, placeholder: "Optional notes shown as a tooltip in the activity builder", axis: .vertical)
        }
        .padding(Metric.spacing("lg"))
    }

    private func resetForm() {
        editing = nil
        copyingFrom = nil
        form = MetricForm()
        error = nil
        tab = "list"
    }

    private func save() {
        working = true
        Task {
            do {
                try await model.save(metric: editing?["id"]?.string, form.payload(editing))
                Haptics.add()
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
    @State private var tab = "list"
    @State private var draft = Draft()
    @State private var error: String?
    @State private var working = false
    @State private var deletingFamily: JSONValue?
    @State private var archivingTag: JSONValue?
    /// A tag being deleted, with what deleting it would remove (…/impact).
    @State private var deleting: DeletePlan?
    /// Merge mode: the tag being merged, the one chosen in the list, and the server's preview.
    @State private var mergeSource: JSONValue?
    @State private var mergeTargetId: String?
    @State private var mergePreview: JSONValue?
    @State private var confirmingMerge = false
    @Environment(AppModel.self) private var app

    struct DeletePlan: Identifiable {
        let tag: JSONValue
        let impact: JSONValue
        var id: String { tag["id"]?.string ?? "" }
    }

    /// ManageActivityTagsModal.module.css metrics.
    private enum Web {
        static let layoutGap: CGFloat = 24
        static let editorPadding: CGFloat = 24
        static let editorGap: CGFloat = 14
        static let colorHeight: CGFloat = 38
        static let swatchSize: CGFloat = 12
        static let rowGap: CGFloat = 10 // web: client/src/components/modals/ManageActivityTagsModal.module.css .list li
        static let rowPadV: CGFloat = 10 // web: client/src/components/modals/ManageActivityTagsModal.module.css .list li
        static let rowPadH: CGFloat = 10 // web: client/src/components/modals/ManageActivityTagsModal.module.css @media (max-width: 640px) .list li
        static let rowRadius: CGFloat = 8 // web: client/src/components/modals/ManageActivityTagsModal.module.css .list li
        static let rowMinHeight: CGFloat = 58 // web: client/src/components/modals/ManageActivityTagsModal.module.css .list li
        static let actionGap: CGFloat = 6 // web: client/src/components/modals/ManageActivityTagsModal.module.css .actions
        static let summaryGap: CGFloat = 3 // web: client/src/components/modals/ManageActivityTagsModal.module.css .summary > div:first-child
        static let summaryMargin: CGFloat = 10 // web: client/src/components/modals/ManageActivityTagsModal.module.css @media (max-width: 640px) .summary
        static let groupGap: CGFloat = 7 // web: client/src/components/modals/ManageActivityTagsModal.module.css .group
        static let groupsGap: CGFloat = 16 // web: client/src/components/modals/ManageActivityTagsModal.module.css .groups
        static let groupsPadBottom: CGFloat = 12 // web: client/src/components/modals/ManageActivityTagsModal.module.css .groups
        static let groupHeaderMinHeight: CGFloat = 28 // web: client/src/components/modals/ManageActivityTagsModal.module.css .groupHeader
        static let archivedOpacity: Double = 0.65 // web: client/src/components/modals/ManageActivityTagsModal.module.css .list li.archived
        static let selectedFill: Double = 8 // web: client/src/components/modals/ManageActivityTagsModal.module.css .list li.selected (brand 8%)
        static let trashSize: CGFloat = 28 // web: client/src/components/modals/ManageActivityTagsModal.module.css .trashBtn
        static let trashIcon: CGFloat = 13 // web: client/src/components/modals/ManageActivityTagsActions.jsx TrashIcon
        static let actionIcon: CGFloat = 14 // web: client/src/components/modals/ManageActivityTagsActions.jsx MergeIcon / ArchiveIcon
        static let arrowFont: CGFloat = 13 // web: client/src/components/modals/ManageActivityTagsModal.module.css .iconActionBtn
        static let hairline: CGFloat = 1 // web: client/src/components/modals/ManageActivityTagsModal.module.css .groupCard border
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
        allTags.filter { !Self.isArchived($0) }
    }

    private var allTags: [JSONValue] { model.tags.value?["tags"]?.array ?? [] }

    private static func isArchived(_ tag: JSONValue) -> Bool {
        tag["archived"]?.bool == true || tag["archived_at"]?.string != nil || tag["is_archived"]?.bool == true
    }

    private static func activities(of tag: JSONValue) -> [JSONValue] { tag["activities"]?.array ?? [] }

    private var editorPrimaryTitle: String? {
        guard tab == "editor" else { return nil }
        if mergeSource != nil { return "Merge tags" }
        return draft.isFamily ? (draft.family == nil ? "Create tag group" : "Save tag group")
            : (draft.tag == nil ? "Create tag" : "Save changes")
    }

    private var editorPrimaryDisabled: Bool {
        if mergeSource != nil { return mergePreview == nil }
        return draft.name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func cancelEditor() {
        mergeSource = nil
        mergeTargetId = nil
        mergePreview = nil
        draft = Draft()
        error = nil
        tab = "list"
    }

    private func submitEditor() {
        if mergeSource != nil {
            if ActivitiesModel.tagResults(mergeSource?["usage"]) > 0 { confirmingMerge = true } else { performMerge() }
        } else {
            save()
        }
    }

    var body: some View {
        WebModal(title: "Manage Activity Tags",
                 primary: editorPrimaryTitle,
                 secondaryTitle: "Cancel",
                 primaryDisabled: editorPrimaryDisabled,
                 working: working, error: error, usesModalBody: false, pinFooter: true,
                 secondaryAction: cancelEditor,
                 primaryAction: submitEditor) {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                FGToggleTabs(items: [("list", "Tags"), ("editor", "Tag Builder")], selection: $tab)
                if tab == "list" {
                    catalogSection
                } else if mergeSource != nil {
                    mergePanel
                } else {
                    editorCard
                }
            }
            .padding(Metric.spacing("sm"))
        }
        .task { await model.tags.load() }
        .fgModal(isPresented: Binding(get: { deletingFamily != nil }, set: { if !$0 { deletingFamily = nil } })) {
            if let family = deletingFamily {
                DeleteConfirmView(title: "Delete tag group?",
                                  message: "Delete the tag group \"\(family["name"]?.string ?? "")\"? Its tags are kept and move to Other tags.",
                                  confirmText: "Delete tag group") {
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
        // "Permanently delete tag?": what it would remove, and its name typed when it's in use.
        .fgModal(item: $deleting) { plan in
            let tagName = plan.tag["name"]?.string ?? ""
            let inUse = (plan.impact["usage"]?["total"]?.number ?? 0) > 0
            DeleteConfirmView(title: "Permanently delete tag?",
                              message: "This cannot be undone. “\(tagName)” will be removed from historical results, plans, and circuit scopes.\n\n\(ActivitiesModel.tagUsageLabel(plan.impact["usage"]))",
                              requiredText: inUse ? tagName : nil,
                              confirmText: "Delete permanently") {
                do {
                    error = nil
                    try await model.hardDelete(tag: plan.tag, confirmation: tagName)
                    if draft.tag?["id"]?.string == plan.id { draft = Draft() }
                    deleting = nil
                    return true
                } catch {
                    self.error = OnlineAction.message(error)
                    return false
                }
            }
        }
        // "Merge tags?": recorded history moves to the target, so a merge that moves instances asks first.
        .fgModal(isPresented: $confirmingMerge) {
            let sourceName = mergeSource?["name"]?.string ?? ""
            let targetName = allTags.first { $0["id"]?.string == mergeTargetId }?["name"]?.string ?? ""
            DeleteConfirmView(title: "Merge tags?",
                              message: "\(ActivitiesModel.tagUsageLabel(mergeSource?["usage"])) tagged “\(sourceName)” will move to “\(targetName)”, and “\(sourceName)” will be removed.\n\nThis cannot be undone.",
                              confirmText: "Merge tags") {
                performMerge()
                return true
            }
        }
    }

    private var editorCard: some View {
        VStack(alignment: .leading, spacing: Web.editorGap) {
            FGToggleTabs(items: [(false, "New tag"), (true, "New tag group")],
                         selection: Binding(get: { draft.isFamily }, set: { isFamily in
                             draft = isFamily ? Draft(isFamily: true) : Draft()
                             error = nil
                         }))
            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                Text(draft.isFamily ? (draft.family == nil ? "Create a tag group" : "Edit tag group")
                     : (draft.tag == nil ? "Create a tag" : "Edit tag"))
                    .font(Metric.font("md", weight: .bold)).foregroundStyle(Palette.textPrimary)
                Text(draft.isFamily ? "Tags in a tag group appear together, in order, in every tag picker."
                     : "Names and colors update everywhere this tag appears.")
                    .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            }
            FGTextField("Name", text: $draft.name, placeholder: draft.isFamily ? "e.g. Grip, Intensity, Surface" : "")
            if draft.isFamily {
                Toggle("Single select — an activity or set can have only one tag from this group.", isOn: $draft.singleSelect)
                    .toggleStyle(.fgCheckbox)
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
                FGSelect(label: "Tag group",
                         options: [("", "No tag group (Other tags)")] + families.compactMap { family in
                             family["id"]?.string.map { ($0, family["name"]?.string ?? "") }
                         },
                         selection: $draft.familyId)
                if let editingTag = draft.tag {
                    let used = Self.activities(of: editingTag)
                    VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                        Rectangle().fill(Palette.border).frame(height: Web.hairline)
                        FGText(used.isEmpty ? "NOT USED ON ANY ACTIVITY YET" : "USED ON \(used.count) ACTIVIT\(used.count == 1 ? "Y" : "IES")",
                               size: .xs, tone: .secondary, weight: .bold)
                        if !used.isEmpty {
                            VStack(spacing: Metric.spacing("xs")) {
                                ForEach(Array(used.enumerated()), id: \.offset) { _, activity in
                                    let count = Int(activity["instances"]?.number ?? 0)
                                    HStack {
                                        FGText(activity["name"]?.string ?? "", size: .sm).lineLimit(1)
                                        Spacer(minLength: Metric.spacing("sm"))
                                        FGText("\(count) instance\(count == 1 ? "" : "s")", size: .xs, tone: .muted)
                                    }
                                    .padding(.vertical, Metric.spacing("2xs"))
                                }
                            }
                        }
                    }
                    .padding(.top, Metric.spacing("xs"))
                }
            }
        }
        .padding(Web.editorPadding)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
    }

    private var catalogSection: some View {
        let activeCount = (model.tags.value?["tags"]?.array ?? []).filter { $0["archived_at"]?.string == nil && $0["is_archived"]?.bool != true }.count
        return VStack(alignment: .leading, spacing: Web.summaryMargin) {
            VStack(alignment: .leading, spacing: Web.summaryGap) {
                FGText("\(activeCount) tag\(activeCount == 1 ? "" : "s") · \(families.count) tag group\(families.count == 1 ? "" : "s")",
                       size: .md, weight: .bold)
                FGText("Any tag can be used on any activity. Tag groups organize tags in pickers.", size: .xs, tone: .muted)
            }
            let grouped = families.map { family in (family as JSONValue?, tags.filter { $0["family_id"]?.string == family["id"]?.string }) }
            let familyIds = Set(families.compactMap { $0["id"]?.string })
            let other = tags.filter { !familyIds.contains($0["family_id"]?.string ?? "") }
            VStack(alignment: .leading, spacing: Web.groupsGap) {
                if tags.isEmpty && families.isEmpty {
                    Text("No tags yet. Create one, or add tags from any activity in a session.")
                        .font(Metric.font("sm")).foregroundStyle(Palette.textMuted).padding(Metric.spacing("lg"))
                } else {
                    ForEach(Array((grouped + [(nil, other)]).enumerated()), id: \.offset) { groupIndex, entry in
                        let (family, rows) = entry
                        if family != nil || !rows.isEmpty {
                            let groupSelected = family != nil && mergeSource == nil && draft.isFamily && draft.family?["id"]?.string == family?["id"]?.string
                            VStack(alignment: .leading, spacing: family != nil ? 0 : Web.groupGap) {
                                HStack(alignment: .top, spacing: Web.actionGap) {
                                    if let family {
                                        let familyName = family["name"]?.string ?? ""
                                        Button {
                                            draft = Draft(family: family, isFamily: true, name: familyName,
                                                          singleSelect: family["single_select"]?.bool ?? false)
                                            tab = "editor"
                                        } label: {
                                            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                                                Text(familyName.uppercased())
                                                    .font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textSecondary)
                                                    .lineLimit(1)
                                                if family["single_select"]?.bool == true { FGBadge("Single select", size: .sm) }
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(BareButtonStyle())
                                        .accessibilityLabel("Edit tag group \(familyName)")
                                        reorderButton("↑", label: "Move \(familyName) earlier", disabled: groupIndex == 0) { reorderFamily(family, by: -1) }
                                        reorderButton("↓", label: "Move \(familyName) later", disabled: groupIndex >= families.count - 1) { reorderFamily(family, by: 1) }
                                        Button { deletingFamily = family } label: {
                                            FGIcon(WebIcons.trash, size: Web.trashIcon)
                                        }
                                        .buttonStyle(.fgIcon(.subtle, size: .sm, dimension: Web.trashSize))
                                        .accessibilityLabel("Delete tag group \(familyName)")
                                    } else {
                                        Text((families.isEmpty ? "Tags" : "Other tags").uppercased())
                                            .font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textSecondary)
                                        Spacer()
                                    }
                                }
                                .frame(minHeight: family == nil ? Web.groupHeaderMinHeight : nil)
                                .padding(.vertical, family != nil ? Web.rowPadV : 0)
                                .padding(.horizontal, family != nil ? Web.rowPadH : 0)
                                if rows.isEmpty {
                                    FGText("No tags in this tag group yet. Open a tag to move it here.", size: .xs, tone: .muted)
                                        .padding(.horizontal, Web.rowPadH)
                                        .padding(.bottom, Web.rowPadV)
                                } else {
                                    ForEach(Array(rows.enumerated()), id: \.offset) { idx, tag in
                                        if family != nil {
                                            Rectangle().fill(Palette.border).frame(height: Web.hairline)
                                        }
                                        tagRow(tag, idx: idx, rows: rows, inGroupCard: family != nil)
                                    }
                                }
                            }
                            .background(groupSelected ? AnyShapeStyle(ColorMix("color-brand-primary", Web.selectedFill, "color-bg-card-alt"))
                                        : family != nil ? AnyShapeStyle(Palette.cardAlt) : AnyShapeStyle(Color.clear),
                                        in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                            .clipShape(RoundedRectangle(cornerRadius: family != nil ? Metric.radius("md") : 0))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md"))
                                .strokeBorder(groupSelected ? AnyShapeStyle(Palette.brand)
                                              : family != nil ? AnyShapeStyle(Palette.border) : AnyShapeStyle(Color.clear), lineWidth: Web.hairline))
                        }
                    }
                }
            }
            .padding(.bottom, Web.groupsPadBottom)
        }
    }

    /// A tag in the list (ManageActivityTagsModal's li, at phone width): its dot, its name over the activities
    /// it's used on, its usage at the right, and its actions under them. In merge mode a row is a choice of target.
    private func tagRow(_ tag: JSONValue, idx: Int, rows: [JSONValue], inGroupCard: Bool) -> some View {
        let archived = Self.isArchived(tag)
        let tagId = tag["id"]?.string ?? ""
        let name = tag["name"]?.string ?? ""
        let isSource = mergeSource?["id"]?.string == tagId
        let isTarget = mergeTargetId == tagId
        let canTarget = mergeSource != nil && !isSource && !archived
        let selected = isTarget || (mergeSource == nil && draft.tag?["id"]?.string == tagId)
        // Ordered within the whole family, not only the rows a filter shows.
        let family = allTags.filter { $0["family_id"]?.string == tag["family_id"]?.string }
        let place = family.firstIndex { $0["id"]?.string == tagId } ?? idx
        return VStack(alignment: .leading, spacing: Web.rowGap) {
            HStack(alignment: .top, spacing: Web.rowGap) {
                Circle().fill(Color(hex: tag["color"]?.string ?? "#64748B"))
                    .frame(width: Web.swatchSize, height: Web.swatchSize)
                    .padding(.top, Metric.spacing("2xs"))
                Button {
                    if mergeSource == nil {
                        draft = Draft(tag: tag, name: name, color: tag["color"]?.string ?? "#64748B", familyId: tag["family_id"]?.string ?? "")
                        tab = "editor"
                    } else if canTarget {
                        chooseMergeTarget(tag)
                        tab = "editor"
                    }
                } label: {
                    VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                        FGText(name, size: .md, weight: .semibold).lineLimit(1)
                        FGText(archived ? "Archived" : ActivitiesModel.tagUsageLabel(tag["usage"]),
                               size: .xs, tone: .muted).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(BareButtonStyle())
                .disabled(mergeSource != nil && !canTarget)
                .accessibilityLabel(mergeSource == nil ? "Edit \(name)" : canTarget ? "Merge \(mergeSource?["name"]?.string ?? "") into \(name)" : name)
                if mergeSource != nil {
                    FGText(isSource ? "Merging" : isTarget ? "Merge into" : canTarget ? "Choose" : "", size: .xs,
                           tone: isSource || isTarget ? .brand : .muted, weight: isSource || isTarget ? .semibold : .normal)
                } else {
                    HStack(spacing: Web.actionGap) {
                        reorderButton("↑", label: "Move \(name) earlier", disabled: place == 0) { reorder(tag, in: family, by: -1) }
                        reorderButton("↓", label: "Move \(name) later", disabled: place == family.count - 1) { reorder(tag, in: family, by: 1) }
                        Button { prepareDelete(tag) } label: {
                            FGIcon(WebIcons.trash, size: Web.trashIcon)
                        }
                        .buttonStyle(.fgIcon(.subtle, size: .sm, dimension: Web.trashSize))
                        .accessibilityLabel("Delete \(name)")
                    }
                }
            }
            if mergeSource == nil {
                HStack(spacing: Web.actionGap) {
                    if archived {
                        iconAction(WebIcons.archiveRestore, label: "Restore \(name)") { run { try await model.setArchived(tag: tag, false) } }
                    }
                    iconAction(WebIcons.merge, label: "Merge \(name) into another tag") { startMerge(tag) }
                    if !archived {
                        iconAction(WebIcons.archive, label: "Archive \(name)") { archivingTag = tag }
                    }
                }
                .padding(.leading, Web.swatchSize + Web.rowGap)
            }
        }
        .padding(.vertical, Web.rowPadV).padding(.horizontal, Web.rowPadH)
        .frame(maxWidth: .infinity, minHeight: Web.rowMinHeight, alignment: .leading)
        .background(selected ? AnyShapeStyle(ColorMix("color-brand-primary", Web.selectedFill, "color-bg-card")) : AnyShapeStyle(Palette.card),
                    in: RoundedRectangle(cornerRadius: inGroupCard ? 0 : Web.rowRadius))
        .overlay {
            if !inGroupCard {
                RoundedRectangle(cornerRadius: Web.rowRadius).strokeBorder(selected ? Palette.brand : Palette.border, lineWidth: Web.hairline)
            }
        }
        .opacity(archived ? Web.archivedOpacity : 1)
    }

    /// ManageActivityTagsActions' Restore, Merge and Archive: icon buttons the size of the row's others.
    private func iconAction(_ icon: LineIcon, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { FGIcon(icon, size: Web.actionIcon) }
            .buttonStyle(.fgIcon(.subtle, size: .sm, dimension: Web.trashSize))
            .accessibilityLabel(label)
    }

    private func reorderButton(_ symbol: String, label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol).font(.system(size: Web.arrowFont, weight: .medium))
        }
        .buttonStyle(.fgIcon(.subtle, size: .sm, dimension: Web.trashSize))
        .disabled(disabled)
        .accessibilityLabel(label)
    }

    private func reorderFamily(_ family: JSONValue, by offset: Int) {
        var ids = families.compactMap { $0["id"]?.string }
        guard let from = ids.firstIndex(of: family["id"]?.string ?? ""), ids.indices.contains(from + offset) else { return }
        ids.swapAt(from, from + offset)
        run { try await model.reorderFamilies(ids: ids); Haptics.tick() }
    }

    private func reorder(_ tag: JSONValue, in family: [JSONValue], by offset: Int) {
        var ids = family.compactMap { $0["id"]?.string }
        guard let from = ids.firstIndex(of: tag["id"]?.string ?? ""), ids.indices.contains(from + offset) else { return }
        ids.swapAt(from, from + offset)
        run { try await model.reorderTags(familyId: tag["family_id"]?.string, ids: ids); Haptics.tick() }
    }

    private func prepareDelete(_ tag: JSONValue) {
        run {
            guard let impact = try await model.tagImpact(tag) else { return }
            deleting = DeletePlan(tag: tag, impact: impact)
        }
    }

    private func startMerge(_ tag: JSONValue) {
        mergeSource = tag
        mergeTargetId = nil
        mergePreview = nil
    }

    private func chooseMergeTarget(_ target: JSONValue) {
        guard let source = mergeSource else { return }
        mergeTargetId = target["id"]?.string
        mergePreview = nil
        run {
            let preview = try await model.previewMerge(ActivitiesModel.mergePayload(source: source, target: target))
            if mergeTargetId == target["id"]?.string { mergePreview = preview }
        }
    }

    private func performMerge() {
        guard let source = mergeSource, let target = allTags.first(where: { $0["id"]?.string == mergeTargetId }) else { return }
        confirmingMerge = false
        run {
            try await model.merge(ActivitiesModel.mergePayload(source: source, target: target))
            mergeSource = nil
            mergeTargetId = nil
            mergePreview = nil
            draft = Draft()
        }
    }

    /// The merge panel in the editor's place: "Merge “X”", the tag it becomes, what that does, the preview.
    private var mergePanel: some View {
        let sourceName = mergeSource?["name"]?.string ?? ""
        let target = allTags.first { $0["id"]?.string == mergeTargetId }
        let previewActivities = mergePreview?["activities"]?.array?.count ?? 0
        return VStack(alignment: .leading, spacing: Web.editorGap) {
            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                FGText("Merge “\(sourceName)”", size: .md, weight: .semibold)
                FGText("Pick the tag it should become from the list.", size: .xs, tone: .muted)
            }
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                FGText("Merge into", size: .sm, tone: .secondary, weight: .semibold)
                HStack(spacing: Metric.spacing("sm")) {
                    if let target {
                        Circle().fill(Color(hex: target["color"]?.string ?? "#64748B")).frame(width: Web.swatchSize, height: Web.swatchSize)
                        FGText(target["name"]?.string ?? "", size: .md)
                    } else {
                        FGText("Choose a tag in the list.", size: .sm, tone: .muted)
                    }
                }
                .padding(.vertical, Metric.spacing("xs")).padding(.horizontal, Web.rowGap)
                .frame(maxWidth: .infinity, minHeight: Web.colorHeight, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
                    .strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 1, dash: target == nil ? [4, 3] : [])))
            }
            FGText(target.map { "Every activity, set, plan, and circuit using “\(sourceName)” will use “\($0["name"]?.string ?? "")” instead, and “\(sourceName)” is removed. This cannot be undone." }
                   ?? "Every activity, set, plan, and circuit using “\(sourceName)” will use the tag you choose instead, and “\(sourceName)” is removed.",
                   size: .sm, tone: .secondary)
            if let mergePreview {
                FGText("\(previewActivities) activit\(previewActivities == 1 ? "y" : "ies") · \(ActivitiesModel.tagUsageLabel(mergePreview["usage"])) after merging",
                       size: .sm, tone: .secondary)
            }
        }
        .padding(Web.editorPadding)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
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
                Haptics.add()
                self.draft = Draft()
                tab = "list"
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
