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
            // Its name to VoiceOver, as the web's date input has: the visible label sits above it, apart.
            .accessibilityLabel(title)
    }
}

/// ProgramOptionsModal: edit, delete, duplicate, plan an event, create, other programs, goals.
/// @web programs/ProgramOptionsModal
struct ProgramOptionsSheet: View {
    let model: ProgramCalendarModel
    let open: (ProgramSheet) -> Void
    let planEvent: () -> Void
    let showProgram: (JSONValue) -> Void
    let showGoals: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var browsing = false
    @State private var search = ""
    @State private var filter = "all"

    /// ProgramOptionsModal.module.css spacing and sizing.
    private enum Web {
        static let optionsGap: CGFloat = 9.5 // web: client/src/components/programs/ProgramOptionsModal.module.css .options
        static let optionPadding: CGFloat = 13.85 // web: client/src/components/programs/ProgramOptionsModal.module.css .option
        static let optionGap: CGFloat = 5 // web: client/src/components/programs/ProgramOptionsModal.module.css .option
        static let radius: CGFloat = 6 // web: client/src/components/programs/ProgramOptionsModal.module.css .option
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
                dismiss()
                showGoals()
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
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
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
                        Text(key == "active" ? "Active Program" : key.capitalized)
                            .font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(members, id: \.self) { program in
                            let shape = RoundedRectangle(cornerRadius: Web.radius)
                            let selected = model.displayProgram?["id"]?.string == program["id"]?.string
                            Button { dismiss(); showProgram(program) } label: {
                                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                                    Text(program["name"]?.string ?? "").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                                    Text("\(Self.displayDate(day(program, "start_date"))) - \(Self.displayDate(day(program, "end_date")))")
                                        .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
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
        .padding(.bottom, Metric.spacing("sm"))
    }

    private static func displayDate(_ iso: String) -> String {
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd"
        parser.locale = Locale(identifier: "en_US_POSIX")
        guard let date = parser.date(from: iso) else { return iso }
        let out = DateFormatter()
        out.dateFormat = "MMM d, yyyy"
        out.locale = Locale(identifier: "en_US_POSIX")
        return out.string(from: date)
    }
}

/// ProgramBuilder: name, description, dates and goals; create, edit, or duplicate into new dates.
/// @web modals/ProgramBuilder
struct ProgramFormSheet: View {
    let model: ProgramCalendarModel
    let editing: String?
    let duplicating: JSONValue?
    let run: (@escaping () async throws -> Void) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var values = ProgramCalendarModel.ProgramValues()
    @State private var errors: [String: String] = [:]
    @State private var color = Color(hex: Web.defaultColorHex)
    @State private var pickingGoals = false

    /// ProgramBuilder.module.css layout metrics.
    private enum Web {
        static let defaultColorHex = "#3A86FF"
        static let formPadding: CGFloat = 24
        static let formGap: CGFloat = 16
        static let labelSize: CGFloat = 12
        static let swatchWidth: CGFloat = 60
        static let swatchHeight: CGFloat = 40
        static let swatchRadius: CGFloat = 4
        static let dateFieldHeight: CGFloat = 44
        static let durationValueSize: CGFloat = 20
        static let warningOpacity: Double = 0.08
    }

    private var goalOptions: [(goal: JSONValue, depth: Int)] {
        GoalTree(rootId: model.rootId, goals: model.goals, levels: app.goalLevels(rootId: model.rootId)).nodes.map { ($0.goal, $0.depth) }
    }

    private var selectedGoalSummary: String {
        let byId = Dictionary(model.goals.compactMap { g in g["id"]?.string.map { ($0, g["name"]?.string ?? "") } },
                              uniquingKeysWith: { first, _ in first })
        let names = values.goalIds.compactMap { byId[$0] }.filter { !$0.isEmpty }
        if names.isEmpty { return "No target goals selected" }
        let shown = names.prefix(3).joined(separator: ", ")
        return names.count > 3 ? "\(shown) +\(names.count - 3) more" : shown
    }

    private var durationWeeks: Int {
        guard !values.startDate.isEmpty, !values.endDate.isEmpty, values.endDate > values.startDate else { return 0 }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        guard let a = f.date(from: values.startDate), let b = f.date(from: values.endDate) else { return 0 }
        let days = Calendar(identifier: .gregorian).dateComponents([.day], from: a, to: b).day ?? 0
        return max(0, Int(ceil(Double(days + 1) / 7.0)))
    }

    var body: some View {
        WebModal(title: editing != nil ? "Edit Program" : duplicating != nil ? "Duplicate Program" : "Create Program",
                 primary: editing != nil ? "Save Changes" : duplicating != nil ? "Duplicate Program" : "Create Program",
                 error: errors["name"] ?? errors["dateRange"] ?? errors["goals"],
                 primaryAction: save) {
            VStack(alignment: .leading, spacing: Web.formGap) {
                FGTextField("Program Name *", text: $values.name, placeholder: "e.g., Spring Marathon Training", error: errors["name"])
                FGTextField("Description", text: $values.description, placeholder: "What is this program about? (Optional)", axis: .vertical, rows: 3)

                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    Text("Target Goals * (Select at least one)")
                        .font(Metric.font(size: Web.labelSize, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    HStack(spacing: Metric.spacing("md")) {
                        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                            Text("\(values.goalIds.count) / \(model.goals.count) selected")
                                .font(Metric.font("sm", weight: .bold)).foregroundStyle(Palette.textPrimary)
                            Text(selectedGoalSummary)
                                .font(Metric.font("xs")).foregroundStyle(Palette.textMuted).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Select Goals") { pickingGoals = true }
                            .buttonStyle(.fg(.secondary))
                            .disabled(model.goals.isEmpty)
                    }
                    .padding(Metric.spacing("md"))
                    .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
                }

                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    Text("Color Code")
                        .font(Metric.font(size: Web.labelSize, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    HStack(spacing: Metric.spacing("md")) {
                        ColorPicker("Program color", selection: $color, supportsOpacity: false)
                            .labelsHidden()
                            .accessibilityLabel("Program color")
                            .frame(width: Web.swatchWidth, height: Web.swatchHeight)
                            .background(color, in: RoundedRectangle(cornerRadius: Web.swatchRadius))
                        Text(color.hexString ?? "#3A86FF")
                            .font(Metric.font("md")).monospaced().foregroundStyle(Palette.textSecondary)
                    }
                }

                HStack(spacing: Metric.spacing("md")) {
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        Text("Start Date *").font(Metric.font(size: Web.labelSize, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                        DayField(title: "Start Date", value: $values.startDate, timeZone: model.timeZone).labelsHidden()
                            .frame(minHeight: Web.dateFieldHeight)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        Text("End Date *").font(Metric.font(size: Web.labelSize, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                        DayField(title: "End Date", value: $values.endDate, timeZone: model.timeZone).labelsHidden()
                            .frame(minHeight: Web.dateFieldHeight)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if durationWeeks > 0 {
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        Text("Program Duration").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                        Text("\(durationWeeks) \(durationWeeks == 1 ? "Week" : "Weeks")")
                            .font(Metric.font(size: Web.durationValueSize, weight: .semibold)).foregroundStyle(Palette.brand)
                    }
                    .padding(Metric.spacing("md"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.brand, lineWidth: 1))
                    .padding(.top, Metric.spacing("sm"))
                }
            }
            .padding(Web.formPadding)
        }
        .overlay {
            if pickingGoals {
                FGGoalPickerModal(variant: .associate, title: "Select Target Goals",
                                  options: goalOptions, levels: app.goalLevels(rootId: model.rootId), initial: values.goalIds,
                                  searchPlaceholder: "Search target goals...",
                                  apply: { values.goalIds = $0 }, close: { pickingGoals = false })
            }
        }
        .onAppear {
            if let source = editing.flatMap(model.syncedProgram) ?? duplicating {
                values = ProgramCalendarModel.ProgramValues(program: source)
                if let hex = values.color { color = Color(hex: hex) }
                if duplicating != nil {
                    values.name = "\(values.name) (copy)"
                    values.startDate = model.today
                    values.endDate = ""
                }
            } else {
                values.startDate = model.today
                values.color = "#3A86FF"
            }
        }
    }

    private func save() {
        values.color = color.hexString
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
/// @web modals/ProgramBlockModal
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
    @State private var weeksText = ""
    @State private var color = Color(hex: Web.defaultColorHex)
    @State private var trackWeeks = false
    @State private var error: String?

    /// ProgramBlockModal.module.css metrics.
    private enum Web {
        static let defaultColorHex = "#3A86FF"
        static let labelSize: CGFloat = 12
        static let swatchWidth: CGFloat = 60
        static let swatchHeight: CGFloat = 40
        static let swatchRadius: CGFloat = 4
        static let lengthFieldWidth: CGFloat = 160
        static let containerGap: CGFloat = 20
        static let containerPadV: CGFloat = 32
        static let containerPadH: CGFloat = 16
        static let dateFieldHeight: CGFloat = 46
    }

    var body: some View {
        WebModal(title: block == nil ? "Add Program Block" : "Edit Program Block", primary: "Save Block", error: error,
                 primaryAction: save) {
            VStack(alignment: .leading, spacing: Web.containerGap) {
                FGTextField("Block Name", text: $name, placeholder: "e.g., Base Build Phase 1")
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    Text("Start Date").font(Metric.font(size: Web.labelSize, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    DayField(title: "Start Date", value: $startDate, timeZone: model.timeZone).labelsHidden()
                        .frame(minHeight: Web.dateFieldHeight)
                }
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    Text("End Date").font(Metric.font(size: Web.labelSize, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    DayField(title: "End Date", value: $endDate, timeZone: model.timeZone).labelsHidden()
                        .frame(minHeight: Web.dateFieldHeight)
                }
                FGTextField("Length (weeks)", text: $weeksText, placeholder: "1")
                    .frame(maxWidth: Web.lengthFieldWidth)
                if let program = model.syncedProgram(programId),
                   let pStart = program["start_date"]?.string?.prefix(10),
                   let pEnd = program["end_date"]?.string?.prefix(10) {
                    Text("Blocks must stay between \(pStart) and \(pEnd).")
                        .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                }
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    Toggle("Track weeks", isOn: $trackWeeks).toggleStyle(.fgCheckbox)
                    Text("Numbers Week 1, 2, 3… across the block on the calendar.")
                        .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                }
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    Text("Color Code").font(Metric.font(size: Web.labelSize, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    HStack(spacing: Metric.spacing("md")) {
                        ColorPicker("Color Code", selection: $color, supportsOpacity: false)
                            .labelsHidden()
                            .accessibilityLabel("Color Code")
                            .frame(width: Web.swatchWidth, height: Web.swatchHeight)
                            .background(color, in: RoundedRectangle(cornerRadius: Web.swatchRadius))
                        Text(color.hexString ?? "#3A86FF").font(Metric.font("md")).monospaced().foregroundStyle(Palette.textSecondary)
                    }
                }
                if let id = block?["id"]?.string {
                    Button("Delete Block", role: .destructive) {
                        run { try await model.deleteBlock(programId: programId, blockId: id); dismiss() }
                    }
                    .buttonStyle(.fg(.danger, size: .sm))
                }
            }
            .padding(EdgeInsets(top: Web.containerPadV, leading: Web.containerPadH,
                                bottom: Web.containerPadV, trailing: Web.containerPadH))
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
        WebModal(title: day == nil ? "New Program Day" : "Edit Day", primary: day == nil ? "Create Day" : "Save", error: error, fillHeight: true, primaryAction: save) {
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
        WebModal(title: period == nil ? "Plan event" : "Edit Event", primary: period == nil ? "Add event" : "Save", error: error, fillHeight: true, primaryAction: save) {
            ModalField(label: "Name") { WebTextField(placeholder: "e.g. Lisbon", text: $name) }
            FGSelect(label: "Kind", options: ProgramCalendarModel.periodKinds.map { ($0.value, $0.label) }, selection: $kind)
            DayField(title: "Start date", value: $start, timeZone: model.timeZone)
            DayField(title: "End date", value: $end, timeZone: model.timeZone)
            HStack {
                Text("Protect streaks")
                    .font(Metric.font("sm", weight: .medium))
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
                Toggle("Protect streaks", isOn: $protects).toggleStyle(.fgSwitch).labelsHidden()
            }
            .padding(.vertical, Metric.spacing("xs"))
            ModalField(label: "Notes") {
                WebTextField(placeholder: "Notes", text: $notes, multiline: true)
                    .frame(minHeight: ComponentSpecs.textAreaDefault.root.height, alignment: .topLeading)
            }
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

/// DeleteProgramModal: how many sessions lose their link, and typing "delete" to confirm.
/// @web modals/DeleteProgramModal
struct DeleteProgramSheet: View {
    let model: ProgramCalendarModel
    let program: JSONValue
    let run: (@escaping () async throws -> Void) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var count: Int?
    @State private var typed = ""

    /// DeleteProgramModal.module.css metrics.
    private enum Web {
        static let copySize: CGFloat = 15
        static let copyLineHeight: CGFloat = 24
        static let promptSize: CGFloat = 13
        static let contentPadV: CGFloat = 24
        static let contentPadH: CGFloat = 12 // web: client/src/components/modals/DeleteProgramModal.module.css .content
        static let contentGap: CGFloat = 16
        static let warningOpacity: Double = 0.1
    }

    var body: some View {
        let name = program["name"]?.string ?? ""
        WebModal(title: "Delete Program", primary: "Delete Program",
                 primaryDisabled: typed != "delete", danger: true) {
            guard let id = program["id"]?.string else { return }
            run { try await model.deleteProgram(id); dismiss() }
        } content: {
            VStack(alignment: .leading, spacing: Web.contentGap) {
                (Text("Are you sure you want to delete ") + Text("\"\(name)\"").bold() + Text("?"))
                    .font(Metric.font(size: Web.copySize))
                    .lineHeight(Web.copySize, Web.copyLineHeight)
                    .foregroundStyle(Palette.textPrimary)
                if let count, count > 0 {
                    HStack(alignment: .top, spacing: Web.contentGap) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(Metric.font("lg"))
                            .foregroundStyle(Palette.warning)
                        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                            Text("Warning").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.danger)
                            Text("\(count) session\(count == 1 ? "" : "s") will lose their association to this program.")
                                .font(Metric.font("md")).foregroundStyle(Palette.textSecondary)
                        }
                    }
                    .padding(Metric.spacing("md"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.danger.opacity(Web.warningOpacity), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.danger, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    (Text("Type ") + Text("delete").bold() + Text(" below to confirm."))
                        .font(Metric.font(size: Web.promptSize)).foregroundStyle(Palette.textMuted)
                    FGTextField(text: $typed, placeholder: "Type \"delete\"")
                }
                .padding(.top, Web.contentGap)
            }
            .padding(EdgeInsets(top: Web.contentPadV, leading: Web.contentPadH,
                                bottom: Web.contentPadV, trailing: Web.contentPadH))
        }
        .task { if let id = program["id"]?.string { count = await model.sessionCount(id) } }
    }
}

/// Program Goals: the program's goals rendered with the shared `FGGoalHierarchy`.
struct ProgramGoalsSheet: View {
    let model: ProgramCalendarModel
    let program: JSONValue
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let ids = Set(program["goal_ids"]?.array?.compactMap(\.string) ?? [])
        let levels = app.goalLevels(rootId: model.rootId)
        let treeNodes = GoalTree(rootId: model.rootId, goals: model.goals, levels: levels).nodes
        let rows = FGGoalHierarchy<EmptyView>.rows(from: treeNodes.map { ($0.goal, $0.depth) })
            .filter { ids.contains($0.goal["id"]?.string ?? "") }
        let matched = model.goals.filter { ids.contains($0["id"]?.string ?? "") }
        WebModal(title: "Program Goals") {
            if matched.isEmpty {
                Text("No goals on this program yet.").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            } else {
                FGGoalHierarchy(
                    rows: rows,
                    levels: levels,
                    edgeState: Dictionary(uniqueKeysWithValues: rows.compactMap { row in
                        row.goal["id"]?.string.map { ($0, row.goal["completed"]?.bool == true ? .completed : .solid) }
                    }),
                    variant: .plan,
                    open: { _ in }
                )
            }
            Text("\(matched.filter { $0["completed"]?.bool == true }.count) of \(matched.count) complete")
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
