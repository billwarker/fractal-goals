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
                SessionPlanCard(model: model, programId: programId, dayId: dayId, date: date, entry: entry,
                                run: run, reload: { await reload() })
                    .id("\(date):\(entry["template"]?["id"]?.string ?? ""):\(entry["row_version"].map { "\($0)" } ?? "")")
            }
            if !unloadedOptional.isEmpty {
                optionalTemplatesCard(unloadedOptional)
            }
        }
        .task(id: date) { await reload() }
    }

    private func describeSections(_ sections: [JSONValue]) -> String {
        let sectionCount = sections.count
        let itemCount = sections.reduce(0) { $0 + ($1["items"]?.array?.count ?? 0) }
        let items = "\(itemCount) \(itemCount == 1 ? "activity" : "activities")"
        return sectionCount > 1 ? "\(items) across \(sectionCount) sections" : items
    }

    /// OptionalTemplateSelector: groups unloaded optional templates into a single card with "Add to day" buttons.
    private func optionalTemplatesCard(_ entries: [JSONValue]) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack(spacing: Metric.spacing("sm")) {
                Text("Optional sessions")
                    .font(Metric.font("md", weight: .semibold))
                    .foregroundStyle(Palette.textPrimary)
                Text("\(entries.count)")
                    .font(Metric.font("xs"))
                    .foregroundStyle(Palette.textMuted)
                Spacer()
            }
            Text("Add the ones you plan to do on this day.")
                .font(Metric.font("xs"))
                .foregroundStyle(Palette.textMuted)
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                let templateId = entry["template"]?["id"]?.string ?? ""
                let templateName = entry["template"]?["name"]?.string ?? "Session"
                let templateHex = entry["template"]?["color"]?.string
                    ?? entry["template"]?["template_color"]?.string
                    ?? SessionTime.defaultTemplateColor
                let sections = entry["sections"]?.array ?? []
                Rectangle().fill(Palette.border).frame(height: 1)
                HStack(alignment: .center, spacing: Metric.spacing("md")) {
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        FeedTemplateBadge(name: templateName, color: templateHex)
                        Text(describeSections(sections))
                            .font(Metric.font("xs"))
                            .foregroundStyle(Palette.textMuted)
                    }
                    Spacer(minLength: 8)
                    Button {
                        run { try await model.loadPlan(programId: programId, dayId: dayId, templateId: templateId, date: date) }
                    } label: {
                        Text("Add to day")
                            .font(Metric.font("xs", weight: .medium))
                            .foregroundStyle(Palette.textPrimary)
                            .padding(.horizontal, Metric.spacing("md")).frame(minHeight: 34)
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add \(templateName) to this day")
                }
                .padding(.vertical, Metric.spacing("2xs"))
            }
        }
        .padding(Metric.spacing("md"))
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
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

struct SessionPlanCard: View {
    let model: ProgramCalendarModel
    let programId: String
    let dayId: String
    let date: String
    let entry: JSONValue
    let run: (@escaping () async throws -> Void) -> Void
    let reload: () async -> Void
    @State private var sections: [JSONValue] = []
    @State private var dirty = false
    @State private var selectedItemKey: String?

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
                Text(entry["source"]?.string == "plan" ? "Planned" : "Template default").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            }
            if readOnly {
                Text("Past program day · this plan can’t be changed.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            } else if !loaded {
                Button {
                    run { try await model.loadPlan(programId: programId, dayId: dayId, templateId: templateId, date: date) }
                } label: { pill("Add to this day") }
                    .buttonStyle(.plain)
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
            ForEach(entry["executed_sessions"]?.array ?? [], id: \.self) { session in
                Label("Logged: \(session["name"]?.string ?? "Session")", systemImage: "checkmark.circle.fill")
                    .font(Metric.font("xs")).foregroundStyle(Palette.success)
            }
            ForEach(Array(sections.enumerated()), id: \.offset) { sectionIndex, section in sectionView(section, index: sectionIndex) }
            if !readOnly && loaded {
                HStack(spacing: Metric.spacing("sm")) {
                    Button {
                        let snapshot = sections
                        run {
                            try await model.savePlan(programId: programId, dayId: dayId, templateId: templateId, date: date,
                                                     sections: snapshot, rowVersion: entry["row_version"])
                        }
                    } label: { pill(dirty ? "Save plan" : "Saved", filled: dirty) }
                        .buttonStyle(.plain).disabled(!dirty)
                    if dirty {
                        Button { sections = entry["sections"]?.array ?? []; dirty = false } label: { pill("Discard changes") }.buttonStyle(.plain)
                    }
                    if entry["source"]?.string == "plan" {
                        Button {
                            run { try await model.resetPlan(programId: programId, dayId: dayId, templateId: templateId, date: date) }
                        } label: { pill("Reset to template") }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(Metric.spacing("md"))
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
        .onAppear { sections = entry["sections"]?.array ?? [] }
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
            Text((section["name"]?.string ?? "Section \(index + 1)").uppercased())
                .font(Metric.font("2xs", weight: .semibold)).tracking(0.6)
                .foregroundStyle(Palette.textMuted)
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
        let metrics = (definition?["metric_definitions"]?.array ?? []).filter { $0["is_active"]?.bool != false }
        let usesSets = definition?["has_sets"]?.bool == true
        let hasNote = !(prescription?["notes"]?.string ?? "").isEmpty

        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    Text(name)
                        .font(Metric.font("md", weight: .semibold))
                        .foregroundStyle(Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        // VoiceOver selects the item by its name; its buttons keep their own actions.
                        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction(.default) { selectedItemKey = isSelected ? nil : itemKey }
                    if isCircuit {
                        Text("Circuit")
                            .font(Metric.font("2xs", weight: .medium))
                            .foregroundStyle(Palette.textSecondary)
                            .padding(.horizontal, 7).padding(.vertical, Metric.spacing("2xs"))
                            .background(Palette.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(Palette.border, lineWidth: 1))
                    }
                }
                Spacer(minLength: 4)
                if !readOnly && loaded {
                    HStack(spacing: Metric.spacing("2xs")) {
                        Button { edit { PlanDraft.move($0, section: section, item: index, by: -1) } } label: {
                            Image(systemName: "arrow.up").font(.system(size: 11)).frame(width: 28, height: 28)
                        }
                        .disabled(index == 0).accessibilityLabel("Move \(name) up")
                        Button { edit { PlanDraft.move($0, section: section, item: index, by: 1) } } label: {
                            Image(systemName: "arrow.down").font(.system(size: 11)).frame(width: 28, height: 28)
                        }
                        .disabled(index == count - 1).accessibilityLabel("Move \(name) down")
                        Button { edit { PlanDraft.remove($0, section: section, item: index) } } label: {
                            Image(systemName: "xmark").font(.system(size: 11, weight: .medium)).frame(width: 28, height: 28)
                        }
                        .accessibilityLabel("Remove \(name) from this plan")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.textSecondary)
                }
            }
            let itemTags = item["tags"]?.array ?? prescription?["tags"]?.array ?? []
            if !itemTags.isEmpty {
                FlowLayout(spacing: Metric.spacing("xs"), lineSpacing: 4) {
                    ForEach(itemTags, id: \.self) { tag in
                        Text(tag["name"]?.string ?? tag.string ?? "")
                            .font(Metric.font(size: 10, weight: .medium)).foregroundStyle(Palette.textSecondary)
                            .padding(.horizontal, 6).padding(.vertical, Metric.spacing("2xs"))
                            .background(Palette.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(Palette.border))
                    }
                }
            }
            if isCircuit {
                circuitPlanBody(circuit: circuit, prescription: prescription, section: section, index: index)
            } else if definition != nil, !metrics.isEmpty {
                if usesSets {
                    let sets = prescription?["sets"]?.array ?? []
                    ForEach(Array(sets.enumerated()), id: \.offset) { setIndex, set in
                        HStack(spacing: 6) {
                            Text("#\(setIndex + 1)").font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textMuted).frame(width: 24, alignment: .leading)
                            FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: 6) {
                                ForEach(metrics, id: \.self) { metric in
                                    inlineMetricField(metric, value: Prescription.entry(set["metrics"]?.array ?? [], metricId: metric["id"]?.string ?? "", splitId: nil)) { number in
                                        edit { PlanDraft.setPrescription($0, section: section, item: index,
                                                                         to: Prescription.withSetValue(prescription, set: setIndex, metricId: metric["id"]?.string ?? "",
                                                                                                       splitId: nil, to: number)) }
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                            if !readOnly {
                                Button { edit { PlanDraft.setPrescription($0, section: section, item: index, to: Prescription.withRemovedSet(prescription, at: setIndex)) } } label: {
                                    Image(systemName: "xmark").font(.system(size: 11)).foregroundStyle(Palette.textMuted).frame(width: 26, height: 26)
                                }
                                .buttonStyle(.plain).accessibilityLabel("Remove set \(setIndex + 1)")
                            }
                        }
                    }
                    if !readOnly && loaded {
                        Button {
                            edit { PlanDraft.setPrescription($0, section: section, item: index, to: Prescription.withAddedSet(prescription)) }
                        } label: {
                            Text("+ Add set")
                                .font(Metric.font("xs", weight: .medium))
                                .foregroundStyle(Palette.textPrimary)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    FlowLayout(spacing: 10, lineSpacing: 6) {
                        ForEach(metrics, id: \.self) { metric in
                            inlineMetricField(metric, value: Prescription.entry(prescription?["metrics"]?.array ?? [], metricId: metric["id"]?.string ?? "", splitId: nil)) { number in
                                edit { PlanDraft.setPrescription($0, section: section, item: index,
                                                                 to: Prescription.withFlatValue(prescription, metricId: metric["id"]?.string ?? "", splitId: nil, to: number)) }
                            }
                        }
                    }
                }
            } else if !Prescription.summary(prescription).isEmpty {
                Text(Prescription.summary(prescription)).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            }
            if !readOnly && loaded && (isSelected || hasNote) {
                TextField("Plan note", text: Binding(get: { prescription?["notes"]?.string ?? "" }, set: { text in
                    edit { PlanDraft.setPrescription($0, section: section, item: index, to: Prescription.withNotes(prescription, text)) }
                }))
                .inputFont(12)
                .padding(.horizontal, Metric.spacing("sm")).frame(minHeight: 32)
                .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
            } else if let notes = prescription?["notes"]?.string, !notes.isEmpty {
                Text(notes).font(Metric.font("xs")).italic().foregroundStyle(Palette.textSecondary)
            }
        }
        .padding(10)
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isSelected ? Palette.brand : Palette.border, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { selectedItemKey = isSelected ? nil : itemKey }
    }

    @ViewBuilder private func circuitPlanBody(circuit: JSONValue?, prescription: JSONValue?, section: Int, index: Int) -> some View {
        let rounds = prescription?["rounds"]?.array ?? []
        let slots = circuit?["slots"]?.array ?? []
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            ForEach(Array(rounds.enumerated()), id: \.offset) { rIdx, round in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Round \(rIdx + 1)").font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textSecondary)
                        Spacer()
                        if !readOnly && loaded {
                            Button {
                                edit { PlanDraft.setPrescription($0, section: section, item: index, to: Prescription.withRemovedRound(prescription, at: rIdx)) }
                            } label: {
                                Image(systemName: "xmark").font(.system(size: 11)).foregroundStyle(Palette.textMuted).frame(width: 24, height: 24)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    let roundActs = round["activities"]?.array ?? []
                    ForEach(Array(slots.enumerated()), id: \.offset) { _, slot in
                        let slotId = slot["id"]?.string ?? ""
                        let actDef = slot["activity_definition_id"]?.string.flatMap { id in model.activities.first { $0["id"]?.string == id } }
                        let slotMetrics = (actDef?["metric_definitions"]?.array ?? []).filter { $0["is_active"]?.bool != false }
                        let entries = roundActs.first { $0["slot_id"]?.string == slotId }?["metrics"]?.array ?? []
                        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                            Text(actDef?["name"]?.string ?? slot["name"]?.string ?? "Activity")
                                .font(Metric.font("xs", weight: .medium)).foregroundStyle(Palette.textPrimary)
                            if !slotMetrics.isEmpty {
                                FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: 4) {
                                    ForEach(slotMetrics, id: \.self) { metric in
                                        inlineMetricField(metric, value: Prescription.entry(entries, metricId: metric["id"]?.string ?? "", splitId: nil)) { number in
                                            edit { PlanDraft.setPrescription($0, section: section, item: index,
                                                                             to: Prescription.withCircuitRoundValue(prescription, round: rIdx, slotId: slotId,
                                                                                                                    metricId: metric["id"]?.string ?? "", splitId: nil, to: number)) }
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
            if !readOnly && loaded {
                Button {
                    edit { PlanDraft.setPrescription($0, section: section, item: index, to: Prescription.withAddedRound(prescription)) }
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

    /// Inline metric row matching mobile web: `Form [ 9 v ] Rating` or `Reps [ 10 ] Count`.
    private func inlineMetricField(_ metric: JSONValue, value: Double?, set: @escaping (Double?) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(metric["name"]?.string ?? "")
                .font(Metric.font("xs"))
                .foregroundStyle(Palette.textSecondary)
            PlanValueField(metric: metric, value: value, readOnly: readOnly || !loaded, commit: set)
            if let unit = metric["unit"]?.string, !unit.isEmpty {
                Text(unit)
                    .font(Metric.font("xs"))
                    .foregroundStyle(Palette.textMuted)
            }
        }
    }
}

/// A planned metric value: dropdown menu when the metric has predefined values, else a text field.
struct PlanValueField: View {
    let metric: JSONValue
    let value: Double?
    let readOnly: Bool
    let commit: (Double?) -> Void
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
        } else {
            TextField("—", text: $draft)
                .inputFont(13)
                .focused($focused)
                .disabled(readOnly)
                .metricKeyboard(duration: false)
                .padding(.horizontal, 6).frame(width: 68, height: 32)
                .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                .onAppear { draft = shown }
                .onChange(of: shown) { _, next in if !focused { draft = next } }
                .onChange(of: focused) { _, now in
                    guard !now, draft != shown else { return }
                    let trimmed = draft.trimmingCharacters(in: .whitespaces)
                    commit(trimmed.isEmpty ? nil : Double(trimmed))
                }
        }
    }
}
