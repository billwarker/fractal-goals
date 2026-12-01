import FractalAPI
import FractalDesign
#if canImport(UIKit)
import UIKit
#endif
import FractalFeatures
import SwiftUI

/// The modals Programs opens: Program Options and its program builder, block, program day, event and
/// delete modals (components/programs/ProgramOptionsModal.jsx, components/modals/*).
enum ProgramSheet: Identifiable {
    case options
    case program(editing: String?, duplicating: JSONValue?)
    case block(programId: String, block: JSONValue?, start: String?, end: String?)
    case day(programId: String, day: JSONValue?)
    case period(JSONValue?, dates: [String])
    case delete(JSONValue)
    case goals(JSONValue)

    var id: String {
        switch self {
        case .options: "options"
        case .program(let id, let source): "program:\(id ?? "")\(source == nil ? "" : ":copy")"
        case .block(_, let block, _, _): "block:\(block?["id"]?.string ?? "new")"
        case .day(_, let day): "day:\(day?["id"]?.string ?? "new")"
        case .period(let period, _): "period:\(period?["id"]?.string ?? "new")"
        case .delete(let program): "delete:\(program["id"]?.string ?? "")"
        case .goals(let program): "goals:\(program["id"]?.string ?? "")"
        }
    }
}

/// Dates as the forms keep them: "yyyy-MM-dd" in the user's zone.
struct DayField: View {
    let title: String
    @Binding var value: String
    let timeZone: TimeZone

    private var formatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    var body: some View {
        DatePicker(title, selection: Binding(get: { formatter.date(from: value) ?? Date() }, set: { value = formatter.string(from: $0) }),
                   displayedComponents: .date)
            .environment(\.timeZone, timeZone)
    }
}

/// ProgramOptionsModal: edit, delete, duplicate, plan an event, create, other programs, goals.
/// @web programs/ProgramOptionsModal
struct ProgramOptionsSheet: View {
    let model: ProgramCalendarModel
    let open: (ProgramSheet) -> Void
    let planEvent: () -> Void
    let showProgram: (JSONValue) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var browsing = false
    @State private var search = ""
    @State private var filter = "all"

    /// ProgramOptionsModal.module.css spacing and sizing.
    private enum Web {
        static let optionsGap: CGFloat = 10
        static let optionPadding: CGFloat = 14.2
        static let optionGap: CGFloat = 5
        static let radius: CGFloat = 6
    }

    var body: some View {
        WebModal(title: browsing ? "Other Programs" : "Program Options", usesModalBody: false) {
            if browsing { programs } else { options }
        }
    }

    @ViewBuilder private var options: some View {
        let program = model.displayProgram
        let missing = program == nil
        VStack(alignment: .leading, spacing: Web.optionsGap) {
            option("Edit Program", "Update the name, dates, description, and attached goals.", disabled: missing) {
                open(.program(editing: program?["id"]?.string, duplicating: nil))
            }
            option("Delete Program", "Remove this program and clear its session associations.", danger: true, disabled: missing) {
                if let program { open(.delete(program)) }
            }
            option("Duplicate Program", "Copy this program's goals, blocks, and planned days into a new date range.", disabled: missing) {
                open(.program(editing: nil, duplicating: program))
            }
            option("Plan an Event", "Select days on the calendar, then choose Plan event (e.g. a vacation that protects streaks).",
                   disabled: missing) { dismiss(); planEvent() }
            option("Create a New Program", "Start another program with its own date range and goals.") {
                open(.program(editing: nil, duplicating: nil))
            }
            option("View Other Programs", "Browse active, upcoming, and completed programs.") { browsing = true }
            option("Program Goals", "View the goals associated with this program and track progress.", disabled: missing) {
                if let program { open(.goals(program)) }
            }
        }
    }

    private func option(_ title: String, _ detail: String, danger: Bool = false, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: Web.radius)
        return Button(action: action) {
            VStack(alignment: .leading, spacing: Web.optionGap) {
                Text(title)
                    .font(Metric.font("md", weight: .semibold))
                    .lineHeight(14, 14 * 1.2)
                    .foregroundStyle(danger ? Palette.danger : Palette.textPrimary)
                Text(detail)
                    .font(Metric.font("xs"))
                    .lineHeight(12, 12 * 1.4)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Web.optionPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.input, in: shape)
            .overlay(shape.strokeBorder(Palette.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        .disabled(disabled)
        .compositingGroup()
        .opacity(disabled ? 0.45 : 1)
    }

    /// The program picker: active, upcoming and completed, searchable.
    @ViewBuilder private var programs: some View {
        let today = model.today
        let day = { (program: JSONValue, key: String) in String((program[key]?.string ?? "").prefix(10)) }
        let group = { (program: JSONValue) -> String in
            if day(program, "start_date") > today { return "upcoming" }
            if !day(program, "end_date").isEmpty && day(program, "end_date") < today { return "completed" }
            return "active"
        }
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        let shown = model.syncedPrograms.filter { query.isEmpty || ($0["name"]?.string ?? "").lowercased().contains(query) }
            .filter { filter == "all" || group($0) == filter }
            .sorted { day($0, "start_date") > day($1, "start_date") }
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            Button("← Back to options") { browsing = false }.buttonStyle(.fg(.secondary, size: .sm))
            VStack(alignment: .leading, spacing: Web.optionsGap) {
                WebTextField(placeholder: "Search programs", text: $search)
                HStack(spacing: Metric.spacing("sm")) {
                    ForEach([("all", "All"), ("active", "Active"), ("upcoming", "Upcoming"), ("completed", "Completed")], id: \.0) { id, label in
                        Button(label) { filter = id }
                            .buttonStyle(.fg(filter == id ? .primary : .secondary, size: .sm))
                    }
                }
            }
            if shown.isEmpty {
                Text("No programs match your filters.").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            }
            ForEach(["active", "upcoming", "completed"], id: \.self) { key in
                let members = shown.filter { group($0) == key }
                if !members.isEmpty {
                    VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                        Text(key.capitalized).font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                        ForEach(members, id: \.self) { program in
                            let shape = RoundedRectangle(cornerRadius: Web.radius)
                            let selected = model.displayProgram?["id"]?.string == program["id"]?.string
                            Button { dismiss(); showProgram(program) } label: {
                                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                                    Text(program["name"]?.string ?? "").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                                    Text("\(day(program, "start_date")) – \(day(program, "end_date"))").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                                }
                                .padding(Metric.spacing("md"))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Palette.input, in: shape)
                                .overlay(shape.strokeBorder(selected ? Palette.brand : Palette.border, lineWidth: 1))
                            }
                            .buttonStyle(BareButtonStyle())
                        }
                    }
                }
            }
        }
    }
}

/// ProgramBuilder: name, description, dates and goals; create, edit, or duplicate into new dates.
struct ProgramFormSheet: View {
    let model: ProgramCalendarModel
    let editing: String?
    let duplicating: JSONValue?
    let run: (@escaping () async throws -> Void) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var values = ProgramCalendarModel.ProgramValues()
    @State private var errors: [String: String] = [:]

    var body: some View {
        WebModal(title: editing != nil ? "Edit Program" : duplicating != nil ? "Duplicate Program" : "Create Program",
                 primary: editing != nil ? "Save" : "Create",
                 error: errors["name"] ?? errors["dateRange"] ?? errors["goals"],
                 primaryAction: save) {
            ModalField(label: "Program name") { WebTextField(placeholder: "Program name", text: $values.name) }
            ModalField(label: "Description") { WebTextField(placeholder: "Description", text: $values.description, multiline: true) }
            ModalField(label: "Dates") {
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    DayField(title: "Start", value: $values.startDate, timeZone: model.timeZone)
                    DayField(title: "End", value: $values.endDate, timeZone: model.timeZone)
                }
            }
            ModalField(label: "Goals") {
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    ForEach(model.goals.sorted { ($0["name"]?.string ?? "") < ($1["name"]?.string ?? "") }, id: \.self) { goal in
                        let id = goal["id"]?.string ?? ""
                        let on = values.goalIds.contains(id)
                        WebCheckbox(label: goal["name"]?.string ?? "", isOn: Binding(
                            get: { on },
                            set: { checked in
                                if checked { if !values.goalIds.contains(id) { values.goalIds.append(id) } }
                                else { values.goalIds.removeAll { $0 == id } }
                            }
                        ))
                    }
                }
            }
        }
        .onAppear {
            if let source = editing.flatMap(model.syncedProgram) ?? duplicating {
                values = ProgramCalendarModel.ProgramValues(program: source)
                if duplicating != nil {
                    values.name = "\(values.name) (copy)"
                    values.startDate = model.today
                    values.endDate = ""
                }
            } else {
                values.startDate = model.today
            }
        }
    }

    private func save() {
        errors = values.errors
        guard errors.isEmpty else { return }
        let snapshot = values, editing = editing, duplicating = duplicating
        run {
            try await model.saveProgram(snapshot, editing: editing, duplicating: duplicating)
            dismiss()
        }
    }
}

/// ProgramBlockModal: a named stretch of the program, with its colour and week tracking.
struct BlockFormSheet: View {
    let model: ProgramCalendarModel
    let programId: String
    let block: JSONValue?
    var start: String?
    var end: String?
    let run: (@escaping () async throws -> Void) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var startDate = ""
    @State private var endDate = ""
    @State private var color = Color.blue
    @State private var trackWeeks = false
    @State private var error: String?

    var body: some View {
        WebModal(title: block == nil ? "Add Block" : "Edit Block", primary: "Save", error: error, primaryAction: save) {
            ModalField(label: "Block name") { WebTextField(placeholder: "Block name", text: $name) }
            DayField(title: "Start", value: $startDate, timeZone: model.timeZone)
            DayField(title: "End", value: $endDate, timeZone: model.timeZone)
            ModalField(label: "Color") {
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    HStack(spacing: Metric.spacing("sm")) {
                        ForEach(["#3a86ff", "#8338ec", "#ff006e", "#fb5607", "#ffbe0b", "#22c55e", "#14b8a6", "#64748b"], id: \.self) { hex in
                            Button { color = Color(hex: hex) } label: {
                                Circle().fill(Color(hex: hex)).frame(width: Metric.spacing("xl"), height: Metric.spacing("xl"))
                                    .overlay(Circle().strokeBorder(color.hexString?.lowercased() == hex ? AnyShapeStyle(Palette.textPrimary) : AnyShapeStyle(Color.clear), lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    ColorPicker("Custom color", selection: $color, supportsOpacity: false)
                }
            }
            Toggle("Track weeks", isOn: $trackWeeks).toggleStyle(.fgSwitch)
            if let id = block?["id"]?.string {
                Button("Delete Block", role: .destructive) {
                    run { try await model.deleteBlock(programId: programId, blockId: id); dismiss() }
                }
                .buttonStyle(.fg(.danger, size: .sm))
            }
        }
        .onAppear {
            name = block?["name"]?.string ?? ""
            startDate = block?["start_date"]?.string ?? start ?? model.today
            endDate = block?["end_date"]?.string ?? end ?? startDate
            if let hex = block?["color"]?.string { color = Color(hex: hex) }
            trackWeeks = block?["track_weeks"]?.bool ?? false
        }
    }

    private func save() {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { error = "Give the block a name."; return }
        guard startDate <= endDate else { error = "End date must be on or after the start date."; return }
        let hex = color.hexString
        run {
            try await model.saveBlock(programId: programId, blockId: block?["id"]?.string, name: name, start: startDate,
                                      end: endDate, color: hex, trackWeeks: trackWeeks)
            dismiss()
        }
    }
}

/// ProgramDayModal: the day's templates, its weekdays (repeating) or specific dates, how many
/// templates complete it, and its goals.
struct DayFormSheet: View {
    let model: ProgramCalendarModel
    let programId: String
    let day: JSONValue?
    let run: (@escaping () async throws -> Void) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var values = ProgramCalendarModel.DayValues()
    @State private var newDate = ""
    @State private var tagCatalog: CachedRead?
    @State private var error: String?

    var body: some View {
        WebModal(title: day == nil ? "New Program Day" : "Edit Day", primary: "Save", error: error, primaryAction: save) {
            ModalField(label: "Day name") { WebTextField(placeholder: "Day name", text: $values.name) }
            ModalField(label: "Session templates") {
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    ForEach(model.templates.sorted { ($0["name"]?.string ?? "") < ($1["name"]?.string ?? "") }, id: \.self) { template in
                        let id = template["id"]?.string ?? ""
                        check(template["name"]?.string ?? "", on: values.templateIds.contains(id)) {
                            if values.templateIds.contains(id) { values.templateIds.removeAll { $0 == id } } else { values.templateIds.append(id) }
                        }
                    }
                }
            }
            ModalField(label: "Weekdays") {
                let siblings = (model.syncedProgram(programId)?["days"]?.array ?? [])
                    .filter { $0["id"]?.string != day?["id"]?.string }
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    ForEach(ProgramCalendarModel.weekdayNames, id: \.self) { name in
                        let takenBy = siblings.first { ($0["weekdays"]?.array ?? []).compactMap(\.string).contains(name) }?["name"]?.string
                        HStack {
                            check(name, on: values.weekdays.contains(name)) {
                                if values.weekdays.contains(name) { values.weekdays.removeAll { $0 == name } } else { values.weekdays.append(name) }
                                values.dates = []
                            }
                            if let takenBy {
                                Text("Taken by \(takenBy)").font(Metric.font("2xs")).foregroundStyle(Palette.warning)
                            }
                        }
                    }
                    if !values.weekdays.isEmpty {
                        Stepper("Every \(values.repeatEveryWeeks) week\(values.repeatEveryWeeks == 1 ? "" : "s")", value: $values.repeatEveryWeeks, in: 1...8)
                    }
                }
            }
            if values.weekdays.isEmpty {
                let siblings = (model.syncedProgram(programId)?["days"]?.array ?? [])
                    .filter { $0["id"]?.string != day?["id"]?.string }
                ModalField(label: "Specific dates") {
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        ForEach(values.dates, id: \.self) { date in
                            let takenBy = siblings.first { ($0["dates"]?.array ?? []).compactMap(\.string).contains(date) }?["name"]?.string
                            HStack {
                                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                                    Text(model.longDate(date)).font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                                    if let takenBy {
                                        Text("Taken by \(takenBy)").font(Metric.font("2xs")).foregroundStyle(Palette.warning)
                                    }
                                }
                                Spacer()
                                Button(role: .destructive) { values.dates.removeAll { $0 == date } } label: { Image(systemName: "minus.circle") }
                                    .accessibilityLabel("Remove \(date)")
                            }
                        }
                        HStack {
                            DayField(title: "Add date", value: $newDate, timeZone: model.timeZone)
                            Button("Add") { if !newDate.isEmpty && !values.dates.contains(newDate) { values.dates.append(newDate); values.dates.sort() } }
                                .buttonStyle(.fg(.secondary, size: .sm))
                        }
                    }
                }
            }
            ModalField(label: "Activities", hint: "Done when completed in any session that day, a quick session included.") {
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    ForEach($values.conditions) { $condition in
                        let activity = model.activities.first { $0["id"]?.string == condition.activityId }
                        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                            HStack {
                                Text(activity?["name"]?.string ?? "Activity").font(Metric.font("base", weight: .semibold))
                                Spacer()
                                Button(role: .destructive) { values.conditions.removeAll { $0.id == condition.id } } label: { Image(systemName: "minus.circle") }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Remove \(activity?["name"]?.string ?? "activity")")
                            }
                            Toggle("Required", isOn: $condition.required).toggleStyle(.fgSwitch)
                            Picker("Tags", selection: $condition.tagMatch) {
                                Text("Containing").tag("contains")
                                Text("Exactly").tag("exact")
                            }
                            .pickerStyle(.segmented)
                            FlowLayout(spacing: Metric.spacing("xs"), lineSpacing: Metric.spacing("xs")) {
                                ForEach((tagCatalog?.value?["tags"]?.array ?? []).filter { $0["archived"]?.bool != true }, id: \.self) { tag in
                                    let id = tag["id"]?.string ?? ""
                                    let on = condition.tagIds.contains(id)
                                    Button {
                                        if on { condition.tagIds.removeAll { $0 == id } } else { condition.tagIds.append(id) }
                                    } label: {
                                        TagChip(tag: tag).opacity(on ? 1 : 0.45)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(on ? .isSelected : [])
                                }
                            }
                        }
                    }
                    Menu("+ Add Activity") {
                        ForEach(model.activities.sorted { ($0["name"]?.string ?? "") < ($1["name"]?.string ?? "") }, id: \.self) { activity in
                            Button(activity["name"]?.string ?? "") {
                                if let id = activity["id"]?.string { values.conditions.append(.init(activityId: id)) }
                            }
                        }
                    }
                }
            }
            if values.itemCount > 1 {
                ModalField(label: "Completion") {
                    Stepper("Complete after \(values.minimum ?? values.itemCount) of \(values.itemCount)",
                            value: Binding(get: { min(values.minimum ?? values.itemCount, values.itemCount) }, set: { values.minimum = $0 }),
                            in: 1...values.itemCount)
                }
            }
            ModalField(label: "Goals") {
                let programGoals = Set(model.syncedProgram(programId)?["goal_ids"]?.array?.compactMap(\.string) ?? [])
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    ForEach(model.goals.filter { programGoals.contains($0["id"]?.string ?? "") }, id: \.self) { goal in
                        let id = goal["id"]?.string ?? ""
                        check(goal["name"]?.string ?? "", on: values.goalIds.contains(id)) {
                            if values.goalIds.contains(id) { values.goalIds.removeAll { $0 == id } } else { values.goalIds.append(id) }
                        }
                    }
                }
            }
            if let id = day?["id"]?.string {
                Button("Delete Day", role: .destructive) { run { try await model.deleteDay(programId: programId, dayId: id); dismiss() } }
                    .buttonStyle(.fg(.danger, size: .sm))
            }
        }
        .onAppear { if let day { values = ProgramCalendarModel.DayValues(day: day) }; newDate = model.today }
        .task {
            let read = model.makeTagCatalog()
            tagCatalog = read
            await read.load()
        }
    }

    private func save() {
        guard !values.name.trimmingCharacters(in: .whitespaces).isEmpty else { error = "Give the day a name."; return }
        let snapshot = values
        run { try await model.saveDay(programId: programId, dayId: day?["id"]?.string, values: snapshot); dismiss() }
    }

    private func check(_ title: String, on: Bool, toggle: @escaping () -> Void) -> some View {
        WebCheckbox(label: title, isOn: Binding(get: { on }, set: { _ in toggle() }))
    }
}

/// CalendarPeriodModal: time off (a vacation, travel, illness) that can protect streaks.
struct PeriodFormSheet: View {
    let model: ProgramCalendarModel
    let period: JSONValue?
    let dates: [String]
    let run: (@escaping () async throws -> Void) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var kind = "vacation"
    @State private var start = ""
    @State private var end = ""
    @State private var protects = true
    @State private var notes = ""
    @State private var error: String?

    var body: some View {
        WebModal(title: period == nil ? "Plan an Event" : "Edit Event", primary: "Save", error: error, primaryAction: save) {
            ModalField(label: "Name") { WebTextField(placeholder: "e.g. Lisbon", text: $name) }
            ModalField(label: "Kind") {
                Picker("Kind", selection: $kind) {
                    ForEach(ProgramCalendarModel.periodKinds, id: \.value) { Text($0.label).tag($0.value) }
                }
                .pickerStyle(.menu)
            }
            DayField(title: "Start date", value: $start, timeZone: model.timeZone)
            DayField(title: "End date", value: $end, timeZone: model.timeZone)
            Toggle("Protect streaks", isOn: $protects).toggleStyle(.fgSwitch)
            ModalField(label: "Notes") { WebTextField(placeholder: "Notes", text: $notes, multiline: true) }
            if let id = period?["id"]?.string {
                Button("Delete Event", role: .destructive) { run { try await model.deletePeriod(id); dismiss() } }
                    .buttonStyle(.fg(.danger, size: .sm))
            }
        }
        .onAppear {
            name = period?["name"]?.string ?? ""
            kind = period?["kind"]?.string ?? "vacation"
            start = period?["start_date"]?.string ?? dates.min() ?? model.today
            end = period?["end_date"]?.string ?? dates.max() ?? start
            protects = period?["protects_streaks"]?.bool ?? true
            notes = period?["notes"]?.string ?? ""
        }
    }

    private func save() {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { error = "Give this event a name."; return }
        if end < start { error = "End date must be on or after the start date."; return }
        let values = (name, kind, start, end, protects, notes)
        run {
            try await model.savePeriod(id: period?["id"]?.string, name: values.0, kind: values.1, start: values.2, end: values.3,
                                       protectsStreaks: values.4, notes: values.5)
            dismiss()
        }
    }
}

/// DeleteProgramModal: how many sessions lose their link, and typing the name when any do.
struct DeleteProgramSheet: View {
    let model: ProgramCalendarModel
    let program: JSONValue
    let run: (@escaping () async throws -> Void) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var count: Int?
    @State private var typed = ""

    var body: some View {
        let name = program["name"]?.string ?? ""
        let needsName = (count ?? 0) > 0
        WebModal(title: "Delete Program", primary: "Delete Program",
                 primaryDisabled: count == nil || (needsName && typed != name), danger: true) {
            guard let id = program["id"]?.string else { return }
            run { try await model.deleteProgram(id); dismiss() }
        } content: {
            Text("Delete “\(name)”? Its blocks and days go with it.").font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
            if let count, count > 0 {
                Text("\(count) session\(count == 1 ? "" : "s") will lose their association to this program.")
                    .font(Metric.font("sm")).foregroundStyle(Palette.warning)
                WebTextField(placeholder: "Type \(name) to confirm", text: $typed)
            }
        }
        .task { if let id = program["id"]?.string { count = await model.sessionCount(id) } }
    }
}

/// Program Goals: the program's goals, done or not.
struct ProgramGoalsSheet: View {
    let model: ProgramCalendarModel
    let program: JSONValue
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let ids = Set(program["goal_ids"]?.array?.compactMap(\.string) ?? [])
        let goals = model.goals.filter { ids.contains($0["id"]?.string ?? "") }
        WebModal(title: "Program Goals") {
            if goals.isEmpty {
                Text("No goals on this program yet.").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            }
            ForEach(goals, id: \.self) { goal in
                HStack {
                    Text(goal["name"]?.string ?? "").font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                    Spacer()
                    if goal["completed"]?.bool == true { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.success) }
                }
            }
            Text("\(goals.filter { $0["completed"]?.bool == true }.count) of \(goals.count) complete")
                .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
        }
    }
}

extension Color {
    /// "#RRGGBB" for a colour the user picked.
    var hexString: String? {
        #if canImport(UIKit)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(self).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        return String(format: "#%02X%02X%02X", Int(red * 255), Int(green * 255), Int(blue * 255))
        #else
        return nil
        #endif
    }
}
