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
        VStack(alignment: .leading, spacing: 12) {
            if availableDates.count > 1 {
                HStack(spacing: 8) {
                    Text("Compare with:").font(Metric.font(size: 12, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    Menu {
                        Button("None") { compareDate = nil; compareRead = nil }
                        ForEach(availableDates.filter { $0 != date }, id: \.self) { other in
                            Button(model.shortDate(other)) { compareDate = other }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(compareDate.map(model.shortDate) ?? "None")
                                .font(Metric.font(size: 12, weight: .medium)).foregroundStyle(Palette.textPrimary)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 10)).foregroundStyle(Palette.textMuted)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border))
                    }
                    Spacer()
                }
            }
            if let compareDate, let refPlans = compareRead?.value?["plans"]?.array, !refPlans.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Comparing: \(model.shortDate(compareDate))")
                            .font(Metric.font(size: 12, weight: .bold)).foregroundStyle(Palette.brand)
                        Spacer()
                        if date >= model.today {
                            Button("Copy plan here") {
                                run {
                                    for entry in refPlans {
                                        if let tid = entry["template"]?["id"]?.string, let secs = entry["sections"]?.array {
                                            try await model.savePlan(programId: programId, dayId: dayId, templateId: tid,
                                                                     date: date, sections: secs, rowVersion: nil)
                                        }
                                    }
                                }
                            }
                            .font(Metric.font(size: 11, weight: .bold)).foregroundStyle(Palette.brand)
                        }
                    }
                    ForEach(Array(refPlans.enumerated()), id: \.offset) { _, ref in
                        let names = (ref["sections"]?.array ?? []).flatMap { $0["items"]?.array ?? [] }.compactMap { $0["name"]?.string }
                        Text("\(ref["template"]?["name"]?.string ?? "Session"): \(names.joined(separator: ", "))")
                            .font(Metric.font(size: 11)).foregroundStyle(Palette.textSecondary).lineLimit(2)
                    }
                }
                .padding(10)
                .background(ColorMix("color-brand-primary", 8, "color-bg-card"), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ColorMix("color-brand-primary", 35, "color-border")))
            }
            if let notice = read?.staleNotice { Text(notice).font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted) }
            if let failure { Text(failure).font(Metric.font(size: 12)).foregroundStyle(Palette.danger) }
            let plans = read?.value?["plans"]?.array ?? []
            if read?.value == nil {
                Text(read?.failure == nil ? "Loading plans…" : "Plans need a connection the first time.")
                    .font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
            }
            ForEach(Array(plans.enumerated()), id: \.offset) { _, entry in
                SessionPlanCard(model: model, programId: programId, dayId: dayId, date: date, entry: entry,
                                run: run, reload: { await reload() })
                    .id("\(date):\(entry["template"]?["id"]?.string ?? ""):\(entry["row_version"].map { "\($0)" } ?? "")")
            }
        }
        .task(id: date) { await reload() }
        .task(id: compareDate) {
            guard let compareDate else { compareRead = nil; return }
            let next = model.makeDayPlans(programId: programId, dayId: dayId, date: compareDate)
            compareRead = next
            await next.load()
        }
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

    private var templateId: String { entry["template"]?["id"]?.string ?? "" }
    private var readOnly: Bool { date < model.today }
    private var loaded: Bool { entry["is_loaded"]?.bool != false }

    var body: some View {
        let color = Color(hex: entry["template"]?["color"]?.string ?? SessionTime.defaultTemplateColor)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(entry["template"]?["name"]?.string ?? "Session").font(Metric.font(size: 14, weight: .semibold)).foregroundStyle(color)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(color.opacity(0.45), lineWidth: 1))
                if entry["is_required"]?.bool == false {
                    Text("Optional").font(Metric.font(size: 11, weight: .medium)).foregroundStyle(Palette.textSecondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .overlay(Capsule().strokeBorder(Palette.border, lineWidth: 1))
                }
                Spacer()
                Text(entry["source"]?.string == "plan" ? "Planned" : "Template default").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
            }
            if readOnly {
                Text("Past program day · this plan can’t be changed.").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
            } else if !loaded {
                Button {
                    run { try await model.loadPlan(programId: programId, dayId: dayId, templateId: templateId, date: date) }
                } label: { pill("Add to this day") }
                    .buttonStyle(.plain)
            }
            if entry["template_changed"]?.bool == true && !readOnly {
                HStack {
                    Text("The template changed since this plan was made.").font(Metric.font(size: 12)).foregroundStyle(Palette.textSecondary)
                    Spacer()
                    Button {
                        run { try await model.pullTemplate(programId: programId, dayId: dayId, templateId: templateId, date: date,
                                                           rowVersion: entry["row_version"]) }
                    } label: { pill("Pull changes") }
                        .buttonStyle(.plain).disabled(dirty)
                }
                .padding(8)
                .background(ColorMix("color-brand-warning", 10, "color-bg-card"), in: RoundedRectangle(cornerRadius: 6))
            }
            ForEach(entry["executed_sessions"]?.array ?? [], id: \.self) { session in
                Label("Logged: \(session["name"]?.string ?? "Session")", systemImage: "checkmark.circle.fill")
                    .font(Metric.font(size: 12)).foregroundStyle(Palette.success)
            }
            ForEach(Array(sections.enumerated()), id: \.offset) { sectionIndex, section in sectionView(section, index: sectionIndex) }
            if !readOnly && loaded {
                HStack(spacing: 8) {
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
        .padding(12)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.border, lineWidth: 1))
        .onAppear { sections = entry["sections"]?.array ?? [] }
    }

    private func edit(_ change: ([JSONValue]) -> [JSONValue]) {
        sections = change(sections)
        dirty = true
    }

    private func pill(_ title: String, filled: Bool = false) -> some View {
        Text(title).font(Metric.font(size: 12, weight: .medium))
            .foregroundStyle(filled ? ThemeColor("color-text-inverse") : Palette.brand)
            .padding(.horizontal, 10).frame(minHeight: 34)
            .background(filled ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(ColorMix("color-brand-primary", 55, "color-border"), lineWidth: 1))
    }

    @ViewBuilder private func sectionView(_ section: JSONValue, index: Int) -> some View {
        let items = section["items"]?.array ?? []
        VStack(alignment: .leading, spacing: 8) {
            Text(section["name"]?.string ?? "Section \(index + 1)").font(Metric.font(size: 12, weight: .bold)).tracking(0.4)
                .foregroundStyle(Palette.textSecondary)
            if items.isEmpty { Text("No activities in this section.").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted) }
            ForEach(Array(items.enumerated()), id: \.offset) { itemIndex, item in
                itemView(item, section: index, index: itemIndex, count: items.count)
            }
            if !readOnly && loaded {
                Menu("+ Add activity") {
                    ForEach(model.activities.sorted { ($0["name"]?.string ?? "") < ($1["name"]?.string ?? "") }, id: \.self) { activity in
                        Button(activity["name"]?.string ?? "") { edit { PlanDraft.add($0, section: index, activity: activity) } }
                    }
                }
                .font(Metric.font(size: 12, weight: .medium))
            }
        }
        .padding(.top, 4)
    }

    private func itemView(_ item: JSONValue, section: Int, index: Int, count: Int) -> some View {
        let definition = item["activity_definition_id"]?.string.flatMap { id in model.activities.first { $0["id"]?.string == id } }
        let name = item["name"]?.string ?? definition?["name"]?.string ?? (item["type"]?.string == "circuit" ? "Circuit" : "Activity")
        let prescription = item["prescription"].present
        let metrics = (definition?["metric_definitions"]?.array ?? []).filter { $0["is_active"]?.bool != false }
        let usesSets = definition?["has_sets"]?.bool == true
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(name).font(Metric.font(size: 14, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                if item["type"]?.string == "circuit" {
                    Text("Circuit").font(Metric.font(size: 10, weight: .medium)).foregroundStyle(Palette.textSecondary)
                        .padding(.horizontal, 5).overlay(Capsule().strokeBorder(Palette.border, lineWidth: 1))
                }
                Spacer()
                if !readOnly && loaded {
                    Button { edit { PlanDraft.move($0, section: section, item: index, by: -1) } } label: { Image(systemName: "arrow.up").frame(width: 30, height: 30) }
                        .disabled(index == 0).accessibilityLabel("Move \(name) up")
                    Button { edit { PlanDraft.move($0, section: section, item: index, by: 1) } } label: { Image(systemName: "arrow.down").frame(width: 30, height: 30) }
                        .disabled(index == count - 1).accessibilityLabel("Move \(name) down")
                    Button { edit { PlanDraft.remove($0, section: section, item: index) } } label: { Image(systemName: "xmark").frame(width: 30, height: 30) }
                        .accessibilityLabel("Remove \(name) from this plan")
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.textSecondary)
            let itemTags = item["tags"]?.array ?? prescription?["tags"]?.array ?? []
            if !itemTags.isEmpty {
                FlowLayout(spacing: 4, lineSpacing: 4) {
                    ForEach(itemTags, id: \.self) { tag in
                        Text(tag["name"]?.string ?? tag.string ?? "")
                            .font(Metric.font(size: 10, weight: .medium)).foregroundStyle(Palette.textSecondary)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Palette.cardAlt, in: Capsule())
                            .overlay(Capsule().strokeBorder(Palette.border))
                    }
                }
            }
            if item["type"]?.string == "circuit" {
                let rounds = Int(prescription?["rounds"]?.number ?? item["rounds"]?.number ?? 3)
                HStack(spacing: 8) {
                    Text("Rounds: \(rounds)").font(Metric.font(size: 12, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    if !readOnly && loaded {
                        Button("−") {
                            var obj = prescription?.object ?? [:]
                            obj["rounds"] = .number(Double(max(1, rounds - 1)))
                            edit { PlanDraft.setPrescription($0, section: section, item: index, to: .object(obj)) }
                        }
                        .frame(width: 28, height: 24).background(Palette.input, in: RoundedRectangle(cornerRadius: 4))
                        Button("+") {
                            var obj = prescription?.object ?? [:]
                            obj["rounds"] = .number(Double(min(20, rounds + 1)))
                            edit { PlanDraft.setPrescription($0, section: section, item: index, to: .object(obj)) }
                        }
                        .frame(width: 28, height: 24).background(Palette.input, in: RoundedRectangle(cornerRadius: 4))
                    }
                }
                .buttonStyle(.plain)
            }
            if definition != nil, !metrics.isEmpty {
                if usesSets {
                    let sets = prescription?["sets"]?.array ?? []
                    ForEach(Array(sets.enumerated()), id: \.offset) { setIndex, set in
                        HStack(spacing: 6) {
                            Text("#\(setIndex + 1)").font(Metric.font(size: 12, weight: .bold)).foregroundStyle(Palette.textMuted).frame(width: 26)
                            ForEach(metrics, id: \.self) { metric in
                                valueField(metric, value: Prescription.entry(set["metrics"]?.array ?? [], metricId: metric["id"]?.string ?? "", splitId: nil)) { number in
                                    edit { PlanDraft.setPrescription($0, section: section, item: index,
                                                                     to: Prescription.withSetValue(prescription, set: setIndex, metricId: metric["id"]?.string ?? "",
                                                                                                   splitId: nil, to: number)) }
                                }
                            }
                            if !readOnly {
                                Button { edit { PlanDraft.setPrescription($0, section: section, item: index, to: Prescription.withRemovedSet(prescription, at: setIndex)) } } label: {
                                    Image(systemName: "minus.circle").foregroundStyle(Palette.textMuted).frame(width: 30, height: 30)
                                }
                                .buttonStyle(.plain).accessibilityLabel("Remove set \(setIndex + 1)")
                            }
                        }
                    }
                    if !readOnly && loaded {
                        Button("+ Add set") { edit { PlanDraft.setPrescription($0, section: section, item: index, to: Prescription.withAddedSet(prescription)) } }
                            .font(Metric.font(size: 12, weight: .medium))
                    }
                } else {
                    HStack(spacing: 6) {
                        ForEach(metrics, id: \.self) { metric in
                            valueField(metric, value: Prescription.entry(prescription?["metrics"]?.array ?? [], metricId: metric["id"]?.string ?? "", splitId: nil)) { number in
                                edit { PlanDraft.setPrescription($0, section: section, item: index,
                                                                 to: Prescription.withFlatValue(prescription, metricId: metric["id"]?.string ?? "", splitId: nil, to: number)) }
                            }
                        }
                    }
                }
            } else if !Prescription.summary(prescription).isEmpty {
                Text(Prescription.summary(prescription)).font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
            } else {
                Text("No planned values.").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
            }
            if !readOnly && loaded {
                TextField("Plan note", text: Binding(get: { prescription?["notes"]?.string ?? "" }, set: { text in
                    edit { PlanDraft.setPrescription($0, section: section, item: index, to: Prescription.withNotes(prescription, text)) }
                }))
                .inputFont(12)
                .padding(.horizontal, 8).frame(minHeight: 32)
                .background(Palette.input, in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border, lineWidth: 1))
            } else if let notes = prescription?["notes"]?.string {
                Text(notes).font(Metric.font(size: 12)).italic().foregroundStyle(Palette.textSecondary)
            }
        }
        .padding(8)
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: 6))
    }

    /// A planned value: blank clears it.
    private func valueField(_ metric: JSONValue, value: Double?, set: @escaping (Double?) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(metric["name"]?.string ?? "")\(metric["unit"]?.string.map { " (\($0))" } ?? "")").font(Metric.font(size: 10)).foregroundStyle(Palette.textMuted)
                .lineLimit(1)
            PlanValueField(value: value, readOnly: readOnly || !loaded, commit: set)
        }
    }
}

/// A planned metric value, saved into the draft when the field is left.
struct PlanValueField: View {
    let value: Double?
    let readOnly: Bool
    let commit: (Double?) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var shown: String { value.map { $0.rounded() == $0 ? String(Int($0)) : String($0) } ?? "" }

    var body: some View {
        TextField("—", text: $draft)
            .inputFont(13)
            .focused($focused)
            .disabled(readOnly)
            .metricKeyboard(duration: false)
            .padding(.horizontal, 6).frame(width: 72, height: 32)
            .background(Palette.input, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border, lineWidth: 1))
            .onAppear { draft = shown }
            .onChange(of: shown) { _, next in if !focused { draft = next } }
            .onChange(of: focused) { _, now in
                guard !now, draft != shown else { return }
                let trimmed = draft.trimmingCharacters(in: .whitespaces)
                commit(trimmed.isEmpty ? nil : Double(trimmed))
            }
    }
}
