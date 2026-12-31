import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// PlanDateColumn and SessionPlanCard: a program day's plans for one date, one card per template.
struct ProgramDayPlans: View {
    let model: ProgramCalendarModel
    let programId: String
    let dayId: String
    let date: String
    var availableDates: [String] = []
    var compareFromDate: String? = nil
    @Binding var path: [Route]
    @State private var read: CachedRead?
    @State private var compareDate: String?
    @State private var compareRead: CachedRead?
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            if let notice = read?.staleNotice { Text(notice).font(Metric.font("xs")).foregroundStyle(Palette.textMuted) }
            if let failure { Text(failure).font(Metric.font("xs")).foregroundStyle(Palette.danger) }
            let plans = read?.value?["plans"]?.array ?? []
            let loadedPlans = plans.filter { $0["is_loaded"]?.bool != false }
            let unloadedOptional = date < model.today ? [] : plans.filter { $0["is_loaded"]?.bool == false }
            if read?.value == nil {
                Text(read?.failure == nil ? "Loading plans…" : "Plans need a connection the first time.")
                    .font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            }
            ForEach(Array(loadedPlans.enumerated()), id: \.offset) { _, entry in
                // A completed template shows its session in the plan card's layout.
                let logged = (entry["logged_sessions"]?.array ?? []).compactMap { $0["id"]?.string }
                if !logged.isEmpty {
                    ForEach(logged, id: \.self) { sessionId in
                        CompletedSessionCard(model: model, sessionId: sessionId, template: entry["template"] ?? .null, path: $path)
                    }
                } else {
                    SessionPlanCard(model: model, programId: programId, dayId: dayId, date: date, entry: entry,
                                    compareFromDate: compareFromDate, path: $path, run: run, reload: { await reload() })
                        .id("\(date):\(entry["template"]?["id"]?.string ?? ""):\(entry["row_version"].map { "\($0)" } ?? "")")
                }
            }
            if !unloadedOptional.isEmpty {
                OptionalTemplateSelector(entries: unloadedOptional) { templateId in
                    run { try await model.loadPlan(programId: programId, dayId: dayId, templateId: templateId, date: date); Haptics.add() }
                }
            }
        }
        .task(id: date) { await reload() }
    }

    private func reload() async {
        let next = model.makeDayPlans(programId: programId, dayId: dayId, date: date)
        read = next
        await next.load()
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            do { failure = nil; try await action(); await reload() } catch { failure = OnlineAction.message(error) }
        }
    }
}

/// @web programs/days/SessionPlanCard
struct SessionPlanCard: View {
    let model: ProgramCalendarModel
    let programId: String
    let dayId: String
    let date: String
    let entry: JSONValue
    var compareFromDate: String? = nil
    @Binding var path: [Route]
    let run: (@escaping () async throws -> Void) -> Void
    let reload: () async -> Void
    @State private var sections: [JSONValue] = []
    @State private var dirty = false
    @State private var saving = false
    @State private var selectedItemKey: String?
    @State private var tagCatalog: CachedRead?

    private var templateId: String { entry["template"]?["id"]?.string ?? "" }
    private var readOnly: Bool { date < model.today }
    private var loaded: Bool { entry["is_loaded"]?.bool != false }

    var body: some View {
        let templateHex = entry["template"]?["color"]?.string
            ?? entry["template"]?["template_color"]?.string
            ?? SessionTime.defaultTemplateColor
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            HStack(spacing: Metric.spacing("sm")) {
                FeedTemplateBadge(name: entry["template"]?["name"]?.string ?? "Session", color: templateHex)
                if entry["is_required"]?.bool == false {
                    Text("Optional").font(Metric.font("2xs", weight: .medium)).foregroundStyle(Palette.textSecondary)
                        .padding(.horizontal, 6).padding(.vertical, Metric.spacing("2xs"))
                        .overlay(Capsule().strokeBorder(Palette.border, lineWidth: 1))
                }
                Spacer()
                if let compareFromDate, !readOnly, loaded {
                    PlanCopyControls(dateLabel: model.shortDate(compareFromDate), allowed: false, onCopy: {})
                }
                Text(entry["source"]?.string == "plan" ? "Planned" : "Template default").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            }
            if readOnly {
                Text("Past program day · this plan can’t be changed.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            } else if !loaded {
                Button {
                    run { try await model.loadPlan(programId: programId, dayId: dayId, templateId: templateId, date: date); Haptics.add() }
                } label: { pill("Add to this day") }
                    .buttonStyle(.plain)
            }
            if let executed = entry["executed_sessions"]?.array, !executed.isEmpty {
                ExecutedPlanSessions(rootId: model.rootId, sessions: executed, path: $path)
            }
            if entry["template_changed"]?.bool == true && !readOnly {
                HStack {
                    Text("The template changed since this plan was made.").font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                    Spacer()
                    Button {
                        run { try await model.pullTemplate(programId: programId, dayId: dayId, templateId: templateId, date: date,
                                                           rowVersion: entry["row_version"]) }
                    } label: { pill("Pull changes") }
                        .buttonStyle(.plain).disabled(dirty)
                }
                .padding(Metric.spacing("sm"))
                .background(ColorMix("color-brand-warning", 10, "color-bg-card"), in: RoundedRectangle(cornerRadius: 6))
            }
            ForEach(Array(sections.enumerated()), id: \.offset) { sectionIndex, section in sectionView(section, index: sectionIndex) }
            if !readOnly && loaded {
                HStack(spacing: Metric.spacing("sm")) {
                    Button {
                        let snapshot = sections
                        saving = true
                        run {
                            defer { saving = false }
                            try await model.savePlan(programId: programId, dayId: dayId, templateId: templateId, date: date,
                                                     sections: snapshot, rowVersion: entry["row_version"])
                            Haptics.add()
                        }
                    } label: { pill(saving ? "Saving…" : entry["plan_id"]?.string != nil ? "Save" : "Save plan", filled: true) }
                        // SessionPlanCard: "Save plan" until it's stored, then "Save", disabled while nothing changed.
                        .buttonStyle(.plain).disabled(saving || (!dirty && entry["plan_id"]?.string != nil))
                    if dirty {
                        Button { sections = entry["sections"]?.array ?? []; dirty = false } label: { pill("Discard changes") }.buttonStyle(.plain)
                    }
                    if entry["source"]?.string == "plan" {
                        Button {
                            run { try await model.resetPlan(programId: programId, dayId: dayId, templateId: templateId, date: date); Haptics.destructive() }
                        } label: { pill("Reset to template") }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(Metric.spacing("md"))
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
        .parityRegion("programs-plan-card")
        .onAppear { sections = entry["sections"]?.array ?? [] }
        .task {
            let read = model.makeTagCatalog()
            tagCatalog = read
            await read.load()
        }
    }

    private func edit(_ change: ([JSONValue]) -> [JSONValue]) {
        sections = change(sections)
        dirty = true
    }

    private func pill(_ title: String, filled: Bool = false) -> some View {
        Text(title).font(Metric.font("xs", weight: .medium))
            .foregroundStyle(filled ? ThemeColor("color-text-inverse") : Palette.brand)
            .padding(.horizontal, 10).frame(minHeight: 34)
            .background(filled ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(ColorMix("color-brand-primary", 55, "color-border"), lineWidth: 1))
    }

    @ViewBuilder private func sectionView(_ section: JSONValue, index: Int) -> some View {
        let items = section["items"]?.array ?? []
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            PlanSectionTitle(name: section["name"]?.string ?? "Section \(index + 1)")
            if items.isEmpty { Text("No activities in this section.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted) }
            ForEach(Array(items.enumerated()), id: \.offset) { itemIndex, item in
                itemView(item, section: index, index: itemIndex, count: items.count)
            }
            if !readOnly && loaded {
                Menu {
                    ForEach(model.activities.sorted { ($0["name"]?.string ?? "") < ($1["name"]?.string ?? "") }, id: \.self) { activity in
                        Button(activity["name"]?.string ?? "") { edit { PlanDraft.add($0, section: index, activity: activity) } }
                    }
                } label: {
                    Text("+ Add activity")
                        .font(Metric.font("xs", weight: .medium))
                        .foregroundStyle(Palette.textSecondary)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                }
            }
        }
        .padding(.top, Metric.spacing("xs"))
    }

    private func itemView(_ item: JSONValue, section: Int, index: Int, count: Int) -> some View {
        let isCircuit = item["type"]?.string == "circuit"
        let definition = !isCircuit
            ? (item["activity_definition_id"]?.string ?? item["activity_id"]?.string).flatMap { id in model.activities.first { $0["id"]?.string == id } }
            : nil
        let circuit = isCircuit
            ? item["circuit_definition_id"]?.string.flatMap { id in model.circuits.first { $0["id"]?.string == id } }
            : nil
        let name = item["name"]?.string ?? definition?["name"]?.string ?? circuit?["name"]?.string ?? (isCircuit ? "Circuit" : "Activity")
        let itemKey = item["item_key"]?.string ?? "\(section):\(index)"
        let isSelected = selectedItemKey == itemKey
        let prescription = item["prescription"].present
        let hasNote = !(prescription?["notes"]?.string ?? "").isEmpty

        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack(alignment: .top, spacing: 6) {
                PlanItemHeading(name: name, isCircuit: isCircuit, isSelected: isSelected) {
                    selectedItemKey = isSelected ? nil : itemKey
                }
                Spacer(minLength: 4)
                if !readOnly && loaded {
                    HStack(spacing: Metric.spacing("2xs")) {
                        FGReorderButtons(labels: ("Move \(name) up", "Move \(name) down"), isFirst: index == 0, isLast: index == count - 1) { offset in
                            edit { PlanDraft.move($0, section: section, item: index, by: offset) }
                        }
                        Button { edit { PlanDraft.remove($0, section: section, item: index) } } label: {
                            Image(systemName: "xmark").font(.system(size: 11, weight: .medium)).frame(width: ReorderWeb.touchSize, height: ReorderWeb.touchSize)
                        }
                        .accessibilityLabel("Remove \(name) from this plan")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.textSecondary)
                }
            }
            let itemTagIds = (prescription?["tags"]?.array ?? []).compactMap(\.string)
            if !itemTagIds.isEmpty || (!readOnly && loaded && isSelected) {
                PlanTagEditor(
                    catalog: tagCatalog?.value,
                    selectedTagIds: itemTagIds,
                    editable: !readOnly && loaded && isSelected
                ) { nextTags in
                    edit { PlanDraft.setPrescription($0, section: section, item: index, to: Prescription.withTags(prescription, nextTags)) }
                }
            }
            PrescriptionInlineEditor(
                isCircuit: isCircuit,
                definition: definition,
                circuit: circuit,
                activities: model.activities,
                prescription: prescription,
                tagCatalog: tagCatalog?.value,
                readOnly: readOnly || !loaded,
                showNoteField: !readOnly && loaded && (isSelected || hasNote),
                notePlaceholder: "Plan note"
            ) { updated in
                edit { PlanDraft.setPrescription($0, section: section, item: index, to: updated) }
            }
        }
        .planItemBox(selected: isSelected)
        .contentShape(Rectangle())
        .onTapGesture { selectedItemKey = isSelected ? nil : itemKey }
    }
}

/// A plan section's title: a heading, read as written (CSS upper-cases it).
/// @web prescriptions/PlanSection
struct PlanSectionTitle: View {
    let name: String

    var body: some View {
        Text(name.uppercased())
            .font(Metric.font("2xs", weight: .semibold)).tracking(0.6)
            .foregroundStyle(Palette.textMuted)
            .accessibilityLabel(name)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A plan item's name, and its badge when it is a circuit.
/// @web prescriptions/PlanItemRow
struct PlanItemHeading: View {
    let name: String
    let isCircuit: Bool
    var isSelected = false
    /// Chooses the item the Goals pane follows. The name is read as a name, with this as one of its actions,
    /// which doesn't make it a button.
    var follow: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            let title = Text(name)
                .font(Metric.font("md", weight: .semibold))
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if let follow {
                title.accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityAction(named: isSelected ? "Stop following in Goals" : "Follow in Goals", follow)
            } else {
                title
            }
            if isCircuit {
                Text("Circuit")
                    .font(Metric.font("2xs", weight: .medium))
                    .foregroundStyle(Palette.textSecondary)
                    .padding(.horizontal, 7).padding(.vertical, Metric.spacing("2xs"))
                    .background(Palette.card, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.border, lineWidth: 1))
            }
        }
    }
}

extension View {
    /// PlanItem.module.css .planItem.
    func planItemBox(selected: Bool = false) -> some View {
        padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(selected ? Palette.brand : Palette.border, lineWidth: 1))
    }
}

/// Shared inline prescription editor used by both Program Day planning (`SessionPlanCard`)
/// and the Template Builder (`TemplateBuilderSheet`).
/// @web prescriptions/PrescriptionEditor
/// @web prescriptions/CircuitPrescriptionEditor
/// @web modals/TemplateItemPlanEditor
struct PrescriptionInlineEditor: View {
    let isCircuit: Bool
    let definition: JSONValue?
    let circuit: JSONValue?
    let activities: [JSONValue]
    let prescription: JSONValue?
    var tagCatalog: JSONValue? = nil
    var readOnly = false
    var showNoteField = true
    var notePlaceholder = "Add a programming note for this activity…"
    /// "logged" when it shows what a session recorded.
    var valueKind = "planned"
    let onChange: (JSONValue?) -> Void
    @State private var selectedSetIndex: Int?

    var body: some View {
        let columns = Prescription.columns(definition)
        let usesSets = definition?["has_sets"]?.bool == true
        let sets = prescription?["sets"]?.array ?? []
        let activeSetIndex = selectedSetIndex.flatMap { sets.indices.contains($0) ? $0 : nil }
        let activityTagIds = (prescription?["tags"]?.array ?? []).compactMap(\.string)

        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            if isCircuit ? circuit != nil : definition != nil {
                PlanDurationField(name: (circuit ?? definition)?["name"]?.string ?? "Activity", seconds: prescription?["duration_seconds"]?.number,
                                  readOnly: readOnly, kind: valueKind) { onChange(Prescription.withDuration(prescription, $0)) }
                    .padding(.horizontal, Metric.spacing("xs"))
            }
            if isCircuit {
                circuitPlanBody.padding(.horizontal, Metric.spacing("xs"))
            } else if definition != nil, !columns.isEmpty {
                if usesSets {
                    ForEach(Array(sets.enumerated()), id: \.offset) { setIndex, set in
                        let isSelected = activeSetIndex == setIndex
                        let setTagIds = (set["tags"]?.array ?? []).compactMap(\.string)
                        let setNote = set["notes"]?.string ?? ""
                        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                            if columns.count > 1 {
                                HStack(spacing: Metric.spacing("xs")) {
                                    FGText("S\(setIndex + 1)", size: .xs, tone: .secondary, weight: .semibold)
                                    Spacer(minLength: 0)
                                    if isSelected || !setTagIds.isEmpty {
                                        PlanTagEditor(
                                            catalog: tagCatalog,
                                            selectedTagIds: setTagIds,
                                            inheritedTagIds: activityTagIds,
                                            editable: !readOnly && isSelected
                                        ) { nextTags in
                                            onChange(Prescription.withSetTags(prescription, set: setIndex, nextTags))
                                        }
                                    }
                                    if !readOnly { removeSetButton(at: setIndex) }
                                }
                                ForEach(columns) { column in
                                    inlineMetricField(column, value: Prescription.entry(set["metrics"]?.array ?? [], metricId: column.metricId, splitId: column.splitId),
                                                      setIndex: setIndex) { number in
                                        onChange(Prescription.withSetValue(prescription, set: setIndex, metricId: column.metricId, splitId: column.splitId, to: number))
                                    }
                                }
                            } else {
                                HStack(spacing: Metric.spacing("xs")) {
                                    FGText("S\(setIndex + 1)", size: .xs, tone: .secondary, weight: .semibold)
                                        .frame(width: PlanEditorWeb.setLabelWidth, alignment: .leading)
                                    ForEach(columns) { column in
                                        inlineMetricField(column, value: Prescription.entry(set["metrics"]?.array ?? [], metricId: column.metricId, splitId: column.splitId),
                                                          setIndex: setIndex) { number in
                                            onChange(Prescription.withSetValue(prescription, set: setIndex, metricId: column.metricId, splitId: column.splitId, to: number))
                                        }
                                    }
                                    Spacer(minLength: 0)
                                    if !readOnly { removeSetButton(at: setIndex) }
                                }
                                if isSelected || !setTagIds.isEmpty {
                                    PlanTagEditor(
                                        catalog: tagCatalog,
                                        selectedTagIds: setTagIds,
                                        inheritedTagIds: activityTagIds,
                                        editable: !readOnly && isSelected
                                    ) { nextTags in
                                        onChange(Prescription.withSetTags(prescription, set: setIndex, nextTags))
                                    }
                                }
                            }
                            if !isSelected && !setNote.isEmpty {
                                FGText(setNote, size: .xs, tone: .muted).italic()
                            }
                        }
                        .padding(.vertical, Metric.spacing("xs"))
                        .padding(.horizontal, Metric.spacing("xs"))
                        .background(isSelected ? AnyShapeStyle(ColorMix("color-brand-success", PlanEditorWeb.selectedTintPct, "transparent")) : AnyShapeStyle(Color.clear),
                                    in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
                            .strokeBorder(isSelected ? AnyShapeStyle(Palette.success) : AnyShapeStyle(Color.clear), lineWidth: PlanEditorWeb.hairline))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard !readOnly else { return }
                            selectedSetIndex = isSelected ? nil : setIndex
                        }
                    }
                    if !readOnly {
                        Button("+ Add set") {
                            onChange(Prescription.withAddedSet(prescription))
                            Haptics.add()
                        }
                        .buttonStyle(.fg(.secondary, size: .sm))
                        .padding(.horizontal, Metric.spacing("xs"))
                        .padding(.top, Metric.spacing("2xs"))
                    }
                } else {
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        ForEach(columns) { column in
                            inlineMetricField(column, value: Prescription.entry(prescription?["metrics"]?.array ?? [], metricId: column.metricId, splitId: column.splitId)) { number in
                                onChange(Prescription.withFlatValue(prescription, metricId: column.metricId, splitId: column.splitId, to: number))
                            }
                        }
                    }
                    .padding(.horizontal, Metric.spacing("xs"))
                }
            }
            if !readOnly && showNoteField {
                let placeholder = activeSetIndex.map { "Add a programming note for set \($0 + 1)…" }
                    ?? (usesSets ? "Add a programming note for this activity, or pick a set…" : notePlaceholder)
                let noteBinding = Binding<String>(
                    get: {
                        if let idx = activeSetIndex { return sets[idx]["notes"]?.string ?? "" }
                        return prescription?["notes"]?.string ?? ""
                    },
                    set: { text in
                        if let idx = activeSetIndex {
                            onChange(Prescription.withSetNotes(prescription, set: idx, text))
                        } else {
                            onChange(Prescription.withNotes(prescription, text))
                        }
                    }
                )
                TextField(placeholder, text: noteBinding)
                    .inputFont(PlanEditorWeb.noteFont)
                    .padding(.horizontal, Metric.spacing("sm")).frame(minHeight: PlanEditorWeb.noteHeight)
                    .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: PlanEditorWeb.hairline))
                    .padding(.horizontal, Metric.spacing("xs"))
                    .padding(.top, Metric.spacing("2xs"))
            } else if let notes = prescription?["notes"]?.string, !notes.isEmpty {
                FGText(notes, size: .xs, tone: .secondary).italic()
                    .padding(.horizontal, Metric.spacing("xs"))
            }
        }
    }

    @ViewBuilder private var circuitPlanBody: some View {
        let rounds = prescription?["rounds"]?.array ?? []
        let slots = (circuit?["slots"]?.array ?? []).sorted { ($0["sort_order"]?.number ?? 0) < ($1["sort_order"]?.number ?? 0) }
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            ForEach(Array(rounds.enumerated()), id: \.offset) { rIdx, round in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Round \(rIdx + 1)").font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textSecondary)
                        Spacer()
                        if !readOnly {
                            Button {
                                onChange(Prescription.withRemovedRound(prescription, at: rIdx))
                                Haptics.remove()
                            } label: {
                                Image(systemName: "xmark").font(.system(size: 11)).foregroundStyle(Palette.textMuted).frame(width: 24, height: 24)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    let roundTagIds = (round["tags"]?.array ?? []).compactMap(\.string)
                    if !roundTagIds.isEmpty {
                        PlanTagEditor(catalog: tagCatalog, selectedTagIds: roundTagIds, editable: false) { _ in }
                    }
                    let roundActs = round["slots"]?.array ?? []
                    ForEach(Array(slots.enumerated()), id: \.offset) { _, slot in
                        let slotId = slot["id"]?.string ?? ""
                        let actDef = slot["activity_definition_id"]?.string.flatMap { id in activities.first { $0["id"]?.string == id } }
                        let slotColumns = Prescription.columns(actDef)
                        let entries = roundActs.first { $0["slot_id"]?.string == slotId }?["metrics"]?.array ?? []
                        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                            Text(actDef?["name"]?.string ?? slot["name"]?.string ?? "Activity")
                                .font(Metric.font("xs", weight: .medium)).foregroundStyle(Palette.textPrimary)
                            if !slotColumns.isEmpty {
                                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                                    ForEach(slotColumns) { column in
                                        inlineMetricField(column, value: Prescription.entry(entries, metricId: column.metricId, splitId: column.splitId)) { number in
                                            onChange(Prescription.withCircuitRoundValue(prescription, round: rIdx, slotId: slotId,
                                                                                        metricId: column.metricId, splitId: column.splitId, to: number))
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(Metric.spacing("sm"))
                .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
            }
            if !readOnly {
                Button {
                    onChange(Prescription.withAddedRound(prescription))
                    Haptics.add()
                } label: {
                    Text("+ Add round")
                        .font(Metric.font("xs", weight: .medium))
                        .foregroundStyle(Palette.textPrimary)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func removeSetButton(at setIndex: Int) -> some View {
        Button {
            selectedSetIndex = nil
            onChange(Prescription.withRemovedSet(prescription, at: setIndex))
            Haptics.remove()
        } label: {
            FGIcon(WebIcons.close, size: PlanEditorWeb.removeIconSize)
        }
        .buttonStyle(.fgIcon(.ghost, size: .sm, dimension: PlanEditorWeb.removeButtonSize))
        .accessibilityLabel("Remove set \(setIndex + 1)")
    }

    /// Inline metric row matching mobile web: `Form [ 9 v ] Rating` or `Reps [ 10 ] Count`.
    private func inlineMetricField(_ column: Prescription.Column, value: Double?, setIndex: Int? = nil,
                                   set: @escaping (Double?) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(column.label)
                .font(Metric.font("xs"))
                .foregroundStyle(Palette.textSecondary)
            // PrescriptionEditor's field name: "Set 2 planned Reps", "planned Bars".
            PlanValueField(metric: column.metric, value: value, readOnly: readOnly, commit: set,
                           spokenName: "\(setIndex.map { "Set \($0 + 1) " } ?? "")\(valueKind) \(column.label)")
            if let unit = column.metric["unit"]?.string, !unit.isEmpty {
                Text(unit)
                    .font(Metric.font("xs"))
                    .foregroundStyle(Palette.textMuted)
            }
        }
    }
}

/// How long an activity or circuit should take, typed as the timer's target is ("30m", "1h30m", "2:30").
/// Empty clears it; read-only shows nothing without one.
/// @web prescriptions/PlanDurationField
struct PlanDurationField: View {
    let name: String
    let seconds: Double?
    let readOnly: Bool
    var kind = "planned"
    let commit: (Double?) -> Void
    @State private var draft = ""
    @State private var failure: String?
    @FocusState private var focused: Bool

    private var shown: String { Prescription.durationText(seconds) }

    var body: some View {
        if !readOnly || !shown.isEmpty {
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                HStack(spacing: Metric.spacing("sm")) {
                    FGText("Duration", size: .xxs, tone: .muted)
                    TextField("30m", text: $draft)
                        .inputFont(PlanEditorWeb.durationFont)
                        .focused($focused)
                        .disabled(readOnly)
                        .submitLabel(.done)
                        .padding(.horizontal, PlanEditorWeb.durationPadX)
                        .frame(width: PlanEditorWeb.durationWidth, height: PlanEditorWeb.durationHeight)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
                            .strokeBorder(failure == nil ? Palette.border : Palette.danger, lineWidth: PlanEditorWeb.hairline))
                        .accessibilityLabel("\(name) \(kind) duration")
                }
                if let failure { FGText(failure, size: .xs, tone: .danger) }
            }
            .onAppear { draft = shown }
            .onChange(of: shown) { _, next in if !focused { draft = next } }
            .onChange(of: draft) { failure = nil }
            .onChange(of: focused) { _, now in if !now { save() } }
        }
    }

    private func save() {
        let text = draft.trimmingCharacters(in: .whitespaces)
        guard text != shown else { return }
        if text.isEmpty { commit(nil); return }
        guard let parsed = MetricValues.targetDuration(text) else { failure = TimeExpression.durationHint; return }
        guard parsed <= Prescription.maxDurationSeconds else { failure = "Use 24h or less"; return }
        commit(parsed)
        draft = Prescription.durationText(parsed)
    }
}

/// A planned metric value: dropdown menu when the metric has predefined values, else a text field.
struct PlanValueField: View {
    let metric: JSONValue
    let value: Double?
    let readOnly: Bool
    let commit: (Double?) -> Void
    var spokenName: String? = nil
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var shown: String { value.map { $0.rounded() == $0 ? String(Int($0)) : String($0) } ?? "" }
    private var predefined: [Double] {
        (metric["predefined_values"]?.array ?? []).compactMap { $0.number ?? $0.string.flatMap(Double.init) }
    }

    private func label(_ n: Double) -> String { n.rounded() == n ? String(Int(n)) : String(n) }

    var body: some View {
        if !predefined.isEmpty {
            Menu {
                Button("—") { commit(nil) }
                ForEach(predefined, id: \.self) { option in
                    Button(label(option)) { commit(option) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(shown.isEmpty ? "—" : shown)
                        .font(Metric.font("sm"))
                        .foregroundStyle(shown.isEmpty ? Palette.textMuted : Palette.textPrimary)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.textSecondary)
                }
                .padding(.horizontal, Metric.spacing("sm"))
                .frame(minWidth: 64, minHeight: 32)
                .fixedSize(horizontal: true, vertical: false)
                .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
            }
            .disabled(readOnly)
            .accessibilityLabel(spokenName ?? metric["name"]?.string ?? "")
        } else {
            TextField(readOnly ? "" : "—", text: $draft)
                .accessibilityLabel(spokenName ?? metric["name"]?.string ?? "")
                .inputFont(13)
                .focused($focused)
                .disabled(readOnly)
                .metricKeyboard(duration: false, text: draft, focused: focused)
                .padding(.horizontal, 6).frame(width: 68, height: 32)
                .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                .onAppear { draft = shown }
                .onChange(of: shown) { _, next in if !focused { draft = next } }
                .onChange(of: focused) { _, now in
                    guard !now, draft != shown else { return }
                    let trimmed = draft.trimmingCharacters(in: .whitespaces)
                    // As a session's field does: an expression ("12+4") is stored as what it works out to.
                    if trimmed.isEmpty {
                        commit(nil)
                    } else if let stored = MetricValues.storage(metric, trimmed), let value = Double(stored) {
                        commit(value)
                    }
                }
        }
    }
}

/// Interactive tag editor for planned activities and sets, backed by the fractal's tag catalog.
/// @web prescriptions/PlanTagEditor
struct PlanTagEditor: View {
    let catalog: JSONValue?
    let selectedTagIds: [String]
    var inheritedTagIds: [String] = []
    let editable: Bool
    let onChange: ([String]) -> Void
    @State private var picking = false
    @State private var search = ""

    private var allTags: [JSONValue] { catalog?["tags"]?.array ?? [] }
    private var families: [JSONValue] { catalog?["families"]?.array ?? [] }

    private var resolvedTags: [JSONValue] {
        let byId = Dictionary(allTags.compactMap { tag in tag["id"]?.string.map { ($0, tag) } }, uniquingKeysWith: { first, _ in first })
        return selectedTagIds.map { id in byId[id] ?? ["id": .string(id), "name": .string(id)] }
    }

    private var groups: [(key: String, label: String, single: Bool, tags: [JSONValue])] {
        let inherited = Set(inheritedTagIds)
        let needle = search.trimmingCharacters(in: .whitespaces).lowercased()
        let visible = allTags.filter { tag in
            let id = tag["id"]?.string ?? ""
            return (tag["archived"]?.bool != true || selectedTagIds.contains(id))
                && !inherited.contains(id)
                && (needle.isEmpty || (tag["name"]?.string ?? "").lowercased().contains(needle))
        }
        let order = { (a: JSONValue, b: JSONValue) -> Bool in
            let (x, y) = (a["sort_order"]?.number ?? 0, b["sort_order"]?.number ?? 0)
            if x != y { return x < y }
            return (a["name"]?.string ?? "").localizedCompare(b["name"]?.string ?? "") == .orderedAscending
        }
        let sorted = families.sorted(by: order)
        let familyIds = Set(sorted.compactMap { $0["id"]?.string })
        var result = sorted.map { family in
            (key: family["id"]?.string ?? "", label: family["name"]?.string ?? "", single: family["single_select"]?.bool == true,
             tags: visible.filter { $0["family_id"]?.string == family["id"]?.string }.sorted(by: order))
        }
        result.append((key: "other", label: sorted.isEmpty ? "Tags" : "Other tags", single: false,
                       tags: visible.filter { !familyIds.contains($0["family_id"]?.string ?? "") }.sorted(by: order)))
        return result.filter { !$0.tags.isEmpty }
    }

    var body: some View {
        FlowLayout(spacing: TagPickerWeb.rowGap, lineSpacing: TagPickerWeb.rowGap) {
            if editable {
                AddTagButton { picking = true }
            }
            ForEach(Array(resolvedTags.enumerated()), id: \.offset) { _, tag in TagChip(tag: tag) }
        }
        .fgDropdown(isPresented: $picking, width: TagPickerWeb.width, margin: TagPickerWeb.margin) {
            pickerContent
        }
    }

    private var pickerContent: some View {
        VStack(alignment: .leading, spacing: .zero) {
            HStack(spacing: Metric.spacing("sm")) {
                FGText("CHOOSE TAGS", size: .xxs, tone: .secondary, weight: .bold)
                Spacer(minLength: 0)
                Button { picking = false } label: {
                    FGIcon(WebIcons.close, size: TagPickerWeb.closeGlyph)
                }
                .buttonStyle(.fgIcon(.ghost, size: .sm, dimension: TagPickerWeb.closeSide))
                .accessibilityLabel("Close tag picker")
            }
            .padding(.top, Metric.spacing("2xs")).padding(.horizontal, Metric.spacing("2xs")).padding(.bottom, Metric.spacing("sm"))
            let assignable = allTags.filter { $0["archived"]?.bool != true }.count - inheritedTagIds.count
            if assignable > PlanEditorWeb.searchThreshold {
                TextField("Search tags", text: $search)
                    .inputFont(PlanEditorWeb.noteFont)
                    .padding(.vertical, Metric.spacing("xs")).padding(.horizontal, Metric.spacing("sm"))
                    .frame(minHeight: TagPickerWeb.fieldMinHeight)
                    .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: PlanEditorWeb.hairline))
                    .padding(.bottom, TagPickerWeb.rowGap)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                    let sections = groups
                    ForEach(Array(sections.enumerated()), id: \.element.key) { index, group in
                        VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                            HStack(alignment: .firstTextBaseline, spacing: TagPickerWeb.rowGap) {
                                FGText(group.label.uppercased(), size: .xxs, tone: .muted, weight: .bold)
                                if group.single { FGText("Single select", size: .xxs, tone: .muted, weight: .medium) }
                            }
                            .padding(.horizontal, Metric.spacing("sm")).padding(.bottom, Metric.spacing("2xs"))
                            ForEach(Array(group.tags.enumerated()), id: \.offset) { _, tag in tagRow(tag, single: group.single) }
                        }
                        .padding(.top, index > 0 ? Metric.spacing("sm") : 0)
                        .overlay(alignment: .top) { if index > 0 { Rectangle().fill(Palette.border).frame(height: PlanEditorWeb.hairline) } }
                        .padding(.top, index > 0 ? Metric.spacing("sm") : 0)
                    }
                    if sections.isEmpty {
                        FGText(search.isEmpty ? "No existing tags" : "No matching tags", size: .xs, tone: .muted)
                            .padding(.vertical, TagPickerWeb.emptyPadV).padding(.horizontal, Metric.spacing("sm"))
                    }
                }
                .padding(.top, Metric.spacing("2xs")).padding(.bottom, Metric.spacing("sm"))
            }
            .frame(maxHeight: TagPickerWeb.optionsMaxHeight)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Metric.spacing("sm"))
        .background(ThemeColor("color-bg-secondary"), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: PlanEditorWeb.hairline))
        .shadow(color: .black.opacity(TagPickerWeb.shadowOpacity), radius: PlanEditorWeb.shadowRadius, y: PlanEditorWeb.shadowY)
    }

    private func tagRow(_ tag: JSONValue, single: Bool) -> some View {
        let id = tag["id"]?.string ?? ""
        let on = selectedTagIds.contains(id)
        let color = tag["color"]?.string.map { Color(hex: $0) } ?? Palette.success.color(dark: false)
        return Button {
            onChange(SessionDetailModel.toggle(selectedTagIds, tag: tag, families: families, catalog: allTags))
        } label: {
            HStack(spacing: Metric.spacing("sm")) {
                ZStack {
                    RoundedRectangle(cornerRadius: single ? PlanEditorWeb.radioRadius : PlanEditorWeb.checkRadius)
                        .fill(on ? AnyShapeStyle(color) : AnyShapeStyle(Palette.input))
                    RoundedRectangle(cornerRadius: single ? PlanEditorWeb.radioRadius : PlanEditorWeb.checkRadius)
                        .strokeBorder(on ? AnyShapeStyle(color) : AnyShapeStyle(ThemeColor("color-border-hover")), lineWidth: PlanEditorWeb.hairline)
                    if on {
                        if single {
                            Circle().fill(Color.white).frame(width: TagPickerWeb.radioDot, height: TagPickerWeb.radioDot)
                        } else {
                            FGIcon(WebIcons.check, size: PlanEditorWeb.checkIconSize, strokeWidth: PlanEditorWeb.checkStroke).foregroundStyle(Color.white)
                        }
                    }
                }
                .frame(width: TagPickerWeb.mark, height: TagPickerWeb.mark)
                Circle().fill(color).frame(width: TagPickerWeb.dot, height: TagPickerWeb.dot)
                FGText("\(tag["name"]?.string ?? "")\(tag["archived"]?.bool == true ? " (archived)" : "")", size: .xs, tone: on ? .primary : .secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, Metric.spacing("xs")).padding(.horizontal, Metric.spacing("sm"))
            .frame(minHeight: TagPickerWeb.optionMinHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private enum PlanEditorWeb {
    static let hairline: CGFloat = 1 // web: client/src/components/prescriptions/PrescriptionEditor.module.css .setBlock
    static let setLabelWidth: CGFloat = 24 // web: client/src/components/prescriptions/PrescriptionEditor.module.css .setToggle
    static let selectedTintPct: Double = 10 // web: client/src/components/prescriptions/PrescriptionEditor.module.css .setBlockSelected
    static let removeButtonSize: CGFloat = 28 // web: client/src/components/prescriptions/PrescriptionEditor.module.css .rowActionSpacer
    static let removeIconSize: CGFloat = 12 // web: client/src/components/prescriptions/PrescriptionEditor.jsx CloseIcon
    static let durationFont: CGFloat = 13 // web: client/src/components/prescriptions/PrescriptionEditor.module.css .valueInput (--font-size-sm)
    static let durationPadX: CGFloat = 6 // web: client/src/components/prescriptions/PrescriptionEditor.module.css .valueInput
    static let durationWidth: CGFloat = 96 // web: client/src/components/prescriptions/PrescriptionEditor.module.css .durationField .valueInput
    static let durationHeight: CGFloat = 32 // web: client/src/components/prescriptions/PrescriptionEditor.module.css .valueInput
    static let noteFont: CGFloat = 12 // web: client/src/components/prescriptions/PrescriptionEditor.module.css .composerInput (--font-size-xs)
    static let noteHeight: CGFloat = 32 // web: client/src/components/prescriptions/PrescriptionEditor.module.css .composerInput
    static let searchThreshold = 5 // web: client/src/components/sessionDetail/ActivityTagEditor.jsx picker search threshold
    static let shadowRadius: CGFloat = 15 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .picker
    static let shadowY: CGFloat = 12 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .picker
    static let radioRadius: CGFloat = 6.5 // web: client/src/components/atoms/Input.jsx radio border-radius
    static let checkRadius: CGFloat = 2.5 // web: client/src/components/atoms/Input.jsx checkbox border-radius
    static let checkIconSize: CGFloat = 10 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .pickerOption
    static let checkStroke: CGFloat = 3 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .pickerOption
}
