import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// pages/ProgramCalendarPage.jsx at phone width: Calendar | Days and Program Options, the month's
/// navigation, the calendar of programs, blocks, completed sessions and day statuses, and the sheet a
/// day (or Show Sidebar) opens.
struct ProgramsView: View {
    @State var model: ProgramCalendarModel
    @Binding var path: [Route]
    @Environment(AppModel.self) private var app
    @State private var sidebar = false
    @State private var failure: String?
    @State private var sheet: ProgramSheet?

    var body: some View {
        GeometryReader { screen in
            let full = screen.size.height
            VStack(spacing: 0) {
                ZStack {
                    VStack(spacing: 0) {
                        AppHeader(model: HeaderModel(app: app, rootId: model.rootId), current: .programs, path: $path)
                        toolbar
                        if model.showingDays {
                            ProgramDaysMain(model: model, path: $path) { day in
                                if let id = model.displayProgram?["id"]?.string { sheet = .day(programId: id, day: day) }
                            }
                        } else {
                        ScrollViewReader { reader in
                        ScrollView {
                            VStack(spacing: 12) {
                                navigation
                                if model.selecting, let label = model.selectionLabel {
                                    Text(label).font(Metric.font(size: 13, weight: .medium)).foregroundStyle(Palette.brand)
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                }
                                if model.stale {
                                    Text("Showing what this phone kept. Connect to refresh.").font(Metric.font(size: 12))
                                        .foregroundStyle(Palette.textMuted)
                                }
                                if let failure = model.failure, model.feed == nil {
                                    Text(failure).font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
                                }
                                Text(model.title).font(Metric.font(size: 20, weight: .bold)).foregroundStyle(Palette.textPrimary)
                                    .accessibilityAddTraits(.isHeader)
                                ProgramMonthGrid(model: model)
                            }
                            .padding(12)
                            .background(Palette.card)
                            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 3) }
                        }
                        .background(Palette.card)
                        .onChange(of: model.continuous) { _, on in
                            if on { Task { try? await Task.sleep(for: .milliseconds(100)); reader.scrollTo("week-\(model.anchorRow)", anchor: .top) } }
                        }
                        }
                        }
                    }
                    BottomSheet(isPresented: Binding(get: { model.selectedDate != nil || sidebar },
                                                     set: { if !$0 { model.selectedDate = nil; sidebar = false } }),
                                height: min(full * 0.82, 760, full - 56)) {
                        if let date = model.selectedDate {
                            ProgramDaySheet(model: model, date: date, path: $path, run: run) { model.selectedDate = nil }
                        } else if sidebar && model.showingDays {
                            ProgramDaysNavigator(model: model, run: run) { sidebar = false }
                        } else if sidebar {
                            ProgramSidebarSheet(model: model, path: $path, edit: { sheet = $0 }) { sidebar = false }
                        }
                    }
                }
                if model.selecting && !model.selectedDates.isEmpty {
                    bulkBar
                } else {
                Button { withAnimation(.easeOut(duration: 0.25)) { sidebar.toggle() } } label: {
                    Text(sidebar ? "Hide Sidebar" : "Show Sidebar").font(Metric.font(size: 14, weight: .medium)).foregroundStyle(Palette.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(EdgeInsets(top: 8, leading: 12, bottom: 12, trailing: 12))
                .background(ThemeColor("color-bg-sidebar"))
                .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
                }
            }
        }
        .background(Palette.appBackground)
        .task { await model.load() }
        .task { await model.observePrograms() }
        .sheet(item: $sheet) { which in
            switch which {
            case .options:
                ProgramOptionsSheet(model: model, open: { next in sheet = nil; Task { try? await Task.sleep(for: .milliseconds(350)); sheet = next } },
                                    planEvent: { model.selecting = true }, showProgram: { program in
                                        model.goTo(String((program["start_date"]?.string ?? "").prefix(10)))
                                    })
            case .program(let editing, let duplicating):
                ProgramFormSheet(model: model, editing: editing, duplicating: duplicating, run: run)
            case .block(let programId, let block, let start, let end):
                BlockFormSheet(model: model, programId: programId, block: block, start: start, end: end, run: run)
            case .day(let programId, let day):
                DayFormSheet(model: model, programId: programId, day: day, run: run)
            case .period(let period, let dates):
                PeriodFormSheet(model: model, period: period, dates: dates, run: run)
            case .delete(let program):
                DeleteProgramSheet(model: model, program: program, run: run)
            case .goals(let program):
                ProgramGoalsSheet(model: model, program: program)
            }
        }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            do { try await action() } catch { failure = OnlineAction.message(error) }
        }
    }

    /// ProgramPageTitle's row: Calendar | Days, and Program Options.
    private var toolbar: some View {
        HStack(spacing: 12) {
            ToggleTabs(items: [("calendar", "Calendar"), ("days", "Days")],
                       value: Binding(get: { model.showingDays ? "days" : "calendar" }, set: { model.showingDays = $0 == "days" }))
            Button { sheet = .options } label: {
                Text("Program Options").font(Metric.font(size: 14, weight: .medium)).foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
        .background(Palette.appBackground)
    }

    /// ProgramCalendarToolbar: ‹ › Today.
    private var navigation: some View {
        HStack(spacing: 6) {
            navButton("‹", label: "Previous month") { model.move(by: -1) }
            navButton("›", label: "Next month") { model.move(by: 1) }
            navButton("Today", label: "Today") { model.goToToday() }
            Button { model.continuous.toggle() } label: {
                HStack(spacing: 6) {
                    PickerCheck(checked: model.continuous).scaleEffect(0.8).frame(width: 16, height: 16)
                    Text("Continuous").font(Metric.font(size: 14, weight: .medium)).foregroundStyle(Palette.textSecondary)
                        .lineLimit(1).fixedSize()
                }
                .frame(minHeight: 44).padding(.horizontal, 4).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(model.continuous ? .isSelected : [])
            Spacer(minLength: 0)
            Button { model.selecting.toggle() } label: {
                Text(model.selecting ? "Selecting" : "Select Days").font(Metric.font(size: 13, weight: .medium))
                    .foregroundStyle(model.selecting ? ThemeColor("color-text-inverse") : Palette.textSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, 10).frame(minHeight: 44)
                    .background(model.selecting ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(ThemeColor("color-bg-card-alt")))
                    .overlay(Rectangle().strokeBorder(model.selecting ? Palette.brand : Palette.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(model.selecting ? .isSelected : [])
        }
    }

    /// ProgramDayStatusBulkBar: how many are picked, then Complete, Rest, Automatic and Cancel.
    private var bulkBar: some View {
        let scheduled = model.scheduledSelection
        let future = scheduled.contains { $0 > model.today }
        let count = model.selectedDates.count
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(count) selected\(scheduled.count != count ? " · \(scheduled.count) scheduled" : "")")
                .font(Metric.font(size: 13, weight: .bold)).foregroundStyle(Palette.textPrimary)
            HStack(spacing: 6) {
                bulkButton("Complete", .complete, enabled: !scheduled.isEmpty && !future) { run { try await model.applyToSelection("complete") } }
                bulkButton("Rest", .rest, enabled: !scheduled.isEmpty) { run { try await model.applyToSelection("rest") } }
                bulkButton("Automatic", .scheduled, enabled: !scheduled.isEmpty) { run { try await model.applyToSelection("automatic") } }
                bulkButton("Cancel", nil, enabled: true) { model.selecting = false }
            }
            HStack(spacing: 6) {
                bulkButton("+ Add Block", nil, enabled: model.selectedProgramId != nil) {
                    let dates = model.selectedDates.sorted()
                    if let id = model.selectedProgramId { sheet = .block(programId: id, block: nil, start: dates.first, end: dates.last) }
                }
                bulkButton("Plan event…", nil, enabled: true) { sheet = .period(nil, dates: model.selectedDates.sorted()) }
            }
            if future {
                Text("Future days cannot be marked complete; Rest or Automatic remains available.")
                    .font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
            }
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 12, trailing: 12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ThemeColor("color-bg-sidebar"))
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    private func bulkButton(_ title: String, _ status: ProgramCalendarModel.Status?, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let status { ProgramStatusMark(status: status).scaleEffect(0.8) }
                Text(title).font(Metric.font(size: 13, weight: .medium)).foregroundStyle(Palette.textPrimary)
            }
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled).opacity(enabled ? 1 : 0.5)
    }

    private func navButton(_ title: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Metric.font(size: 14, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                .frame(minWidth: 44, minHeight: 44).padding(.horizontal, title.count > 1 ? 10 : 0)
                .background(ThemeColor("color-bg-card-alt"))
                .overlay(Rectangle().strokeBorder(Palette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// ProgramCalendarView's month: the weekday row, then each day's number, its sessions and status.
struct ProgramMonthGrid: View {
    let model: ProgramCalendarModel
    @Environment(\.colorScheme) private var scheme
    @State private var topRows: Set<Int> = []

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], id: \.self) { name in
                    Text(name).font(Metric.font(size: 13, weight: .medium)).foregroundStyle(Palette.brand)
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .overlay(alignment: .trailing) { Rectangle().fill(Palette.border).frame(width: 1) }
                }
            }
            .overlay(Rectangle().strokeBorder(Palette.border, lineWidth: 1))
            ForEach(Array(model.weeks.enumerated()), id: \.offset) { index, week in
                HStack(spacing: 0) {
                    ForEach(week) { day in cell(day).zIndex(model.labels(on: day.date).isEmpty ? 0 : 1) }
                }
                .id("week-\(index)")
                .onScrollVisibilityChange(threshold: 0.6) { visible in
                    // The title reads the top visible row's month, as the continuous view's does.
                    if visible && model.continuous { topRows.insert(index) } else { topRows.remove(index) }
                    if model.continuous, let top = topRows.min() { model.visibleMonth = model.month(ofRow: model.weeks[top]) }
                }
            }
        }
        .overlay(Rectangle().strokeBorder(Palette.border, lineWidth: 1))
    }

    private func cell(_ day: ProgramCalendarModel.Day) -> some View {
        let tint = model.cellColor(on: day.date)
        let today = day.date == model.today
        let status = model.status(on: day.date)
        let chips = model.sessionChips(on: day.date)
        let labels = model.labels(on: day.date)
        let picked = model.selecting && model.selectedDates.contains(day.date)
        let hasDeadline = model.goals.contains { String(($0["deadline"]?.string ?? "").prefix(10)) == day.date }
        let periodName = (model.feed?["periods"]?.array ?? model.feed?["calendar_periods"]?.array ?? []).first { period in
            let s = String((period["start_date"]?.string ?? "").prefix(10))
            let e = String((period["end_date"]?.string ?? "").prefix(10))
            return !s.isEmpty && day.date >= s && day.date <= e
        }?["name"]?.string
        let isStreak = status == .complete
        return Button { if model.selecting { model.toggle(day.date) } else { model.selectedDate = day.date } } label: {
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 2) {
                    if isStreak {
                        Image(systemName: "flame.fill").font(.system(size: 8)).foregroundStyle(Palette.warning)
                    }
                    if hasDeadline {
                        Image(systemName: "flag.fill").font(.system(size: 8)).foregroundStyle(Palette.danger)
                    }
                    Spacer(minLength: 0)
                    Text(model.continuous && day.number == 1 ? model.shortMonth(day.date) + " 1" : "\(day.number)")
                        .font(Metric.font(size: 12, weight: today || (model.continuous && day.number == 1) ? .bold : .regular))
                        .foregroundStyle(day.inMonth ? Palette.textPrimary : Palette.textMuted)
                }
                if let periodName {
                    Text(periodName).font(Metric.font(size: 8, weight: .semibold)).foregroundStyle(Palette.brand)
                        .lineLimit(1).padding(.horizontal, 3)
                        .background(ColorMix("color-brand-primary", 14, "transparent"), in: Capsule())
                }
                VStack(spacing: 3) {
                    if let status {
                        ProgramStatusMark(status: status)
                            .frame(maxWidth: .infinity, minHeight: 22)
                            .background(ColorMix("color-text-muted", 8, "transparent"), in: RoundedRectangle(cornerRadius: 4))
                    }
                    ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                        let color = chip.color.map { Color(hex: $0) } ?? Palette.brand.color(dark: false)
                        Text(chip.title).font(Metric.font(size: 10, weight: .bold))
                            .foregroundStyle(chip.quick ? AnyShapeStyle(Palette.textPrimary) : AnyShapeStyle(color))
                            .lineLimit(1).truncationMode(.tail)
                            .padding(.horizontal, 4)
                            .frame(maxWidth: .infinity, minHeight: 18)
                            .overlay { if !chip.quick { RoundedRectangle(cornerRadius: 4).strokeBorder(color, lineWidth: 1) } }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(3)
            // Block and program names run on into the next days, as the calendar's labels do.
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 4) {
                    ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                        Text(label.text).font(Metric.font(size: 10, weight: label.program ? .semibold : .regular))
                            .italic(!label.program).foregroundStyle(Palette.textSecondary)
                    }
                }
                .fixedSize()
                .padding(.leading, 3).padding(.bottom, 12)
            }
            .frame(maxWidth: .infinity, minHeight: 86, alignment: .top)
            // --program-calendar-color-weight: 18% light, 32% dark, over the card.
            .background(tint.map { AnyShapeStyle(ColorMix(.hex($0), scheme == .dark ? 32 : 18, "color-bg-card")) } ?? AnyShapeStyle(.clear))
            .overlay(Rectangle().strokeBorder(Palette.border.opacity(0.6), lineWidth: 0.5))
            .overlay { if today { Rectangle().strokeBorder(Palette.brand, lineWidth: 2) } }
            .overlay { if picked { Rectangle().fill(ColorMix("color-brand-primary", 22, "transparent")).overlay(Rectangle().strokeBorder(Palette.brand, lineWidth: 2)) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(model.longDate(day.date)), \(ProgramCalendarModel.statusLabel(status))\(chips.isEmpty ? "" : ", \(chips.count) sessions")")
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

/// ProgramDayStatusMark: ✓ met, ✗ missed, a moon for rest, a blue circle while scheduled.
struct ProgramStatusMark: View {
    let status: ProgramCalendarModel.Status

    var body: some View {
        switch status {
        case .complete: Text("✓").font(Metric.font(size: 14, weight: .bold)).foregroundStyle(Palette.success)
        case .missed: CloseGlyph().stroke(Palette.danger, style: StrokeStyle(lineWidth: 2, lineCap: .round)).frame(width: 15, height: 15)
        case .rest: Image(systemName: "moon.zzz.fill").font(.system(size: 11)).foregroundStyle(Palette.textMuted)
        case .scheduled: Circle().strokeBorder(Palette.brand, lineWidth: 1.2).frame(width: 11, height: 11)
        }
    }
}

/// ProgramDayPane: the day's status (and changing it), what's scheduled (unschedule, move, or schedule
/// another program day), its sessions (and what they count toward), and its notes.
struct ProgramDaySheet: View {
    let model: ProgramCalendarModel
    let date: String
    @Binding var path: [Route]
    let run: (@escaping () async throws -> Void) -> Void
    let close: () -> Void
    @State private var detail: CachedRead?
    @State private var moving: String?
    @State private var moveTo = ""
    @State private var note = ""

    private var programId: String? { model.program(on: date)?["id"]?.string }

    var body: some View {
        let status = model.status(on: date)
        let days = model.programDays(on: date)
        let manual = days.compactMap { $0["manual_status"]?.string }.first
        let info = detail?.value?["detail"]
        VStack(spacing: 0) {
            HStack {
                Text(model.longDate(date)).font(Metric.font(size: 16, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                        .frame(width: 32, height: 32)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border, lineWidth: 1))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 6)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let program = model.program(on: date), let programId {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(program["name"]?.string ?? "").font(Metric.font(size: 14, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                            if let block = model.block(on: date)?["name"]?.string {
                                Text(block).font(Metric.font(size: 13)).italic().foregroundStyle(Palette.textSecondary)
                            }
                        }
                        HStack(spacing: 8) {
                            if let status { ProgramStatusMark(status: status) }
                            Text(ProgramCalendarModel.statusLabel(status)).font(Metric.font(size: 14)).foregroundStyle(Palette.textPrimary)
                            Spacer()
                            Menu {
                                Button("Mark complete") { run { try await model.setStatus("complete", on: [date]); await reload() } }
                                    .disabled(date > model.today)
                                Button("Mark rest") { run { try await model.setStatus("rest", on: [date]); await reload() } }
                                if manual != nil {
                                    Button("Use automatic status") { run { try await model.setStatus("automatic", on: [date]); await reload() } }
                                }
                            } label: { pill("Change status") }
                        }
                        scheduled(programId: programId, info: info)
                        sessions(programId: programId, info: info)
                        notes(programId: programId, info: info)
                    } else {
                        Text("No program runs on this day.").font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
                        completedFromFeed
                    }
                }
                .padding(16)
            }
        }
        .task(id: date) { await reload() }
    }

    private func reload() async {
        guard let programId else { return }
        let read = model.makeDayDetail(programId: programId, date: date)
        detail = read
        await read.load()
    }

    private func pill(_ title: String) -> some View {
        Text(title).font(Metric.font(size: 13, weight: .medium)).foregroundStyle(Palette.brand)
            .padding(.horizontal, 10).frame(minHeight: 36)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(ColorMix("color-brand-primary", 55, "color-border"), lineWidth: 1))
    }

    private func section(_ text: String) -> some View {
        Text(text.uppercased()).font(Metric.font(size: 11, weight: .bold)).tracking(0.6).foregroundStyle(Palette.textMuted)
    }

    /// Each scheduled program day, with Unschedule and Move; Schedule another day here.
    @ViewBuilder private func scheduled(programId: String, info: JSONValue?) -> some View {
        let occurrences = info?["occurrences"]?.array ?? model.programDays(on: date).flatMap { $0["occurrences"]?.array ?? [] }
        let definitions = model.syncedProgram(programId)?["days"]?.array ?? []
        let here = Set(occurrences.compactMap { $0["program_day_id"]?.string })
        HStack {
            section("Scheduled")
            Spacer()
            let available = definitions.filter { !here.contains($0["id"]?.string ?? "") }
            if !available.isEmpty {
                Menu {
                    ForEach(Array(available.enumerated()), id: \.offset) { _, day in
                        Button(day["name"]?.string ?? "Program day") {
                            if let dayId = day["id"]?.string { run { try await model.schedule(programId: programId, dayId: dayId, on: date); await reload() } }
                        }
                    }
                } label: { pill("+ Schedule") }
            }
        }
        if occurrences.isEmpty { Text("Nothing scheduled.").font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted) }
        ForEach(Array(occurrences.enumerated()), id: \.offset) { _, occurrence in
            let dayId = occurrence["program_day_id"]?.string ?? ""
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(occurrence["name"]?.string ?? "Program day").font(Metric.font(size: 14, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    Spacer()
                    Menu {
                        Button("Move to another date…") { moving = dayId; moveTo = date }
                        Button("Unschedule", role: .destructive) {
                            run { try await model.unschedule(programId: programId, dayId: dayId, on: date); await reload() }
                        }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 32).contentShape(Rectangle())
                    }
                    .accessibilityLabel("\(occurrence["name"]?.string ?? "Program day") options")
                }
                let templates = (occurrence["templates"]?.array ?? []).compactMap { $0["name"]?.string }
                if !templates.isEmpty {
                    Text(templates.joined(separator: " · ")).font(Metric.font(size: 12)).foregroundStyle(Palette.textSecondary)
                }
                if moving == dayId {
                    HStack {
                        DayField(title: "Move to", value: $moveTo, timeZone: model.timeZone)
                        Button("Move") {
                            let target = moveTo
                            moving = nil
                            run { try await model.move(programId: programId, dayId: dayId, from: date, to: target) }
                        }
                        .disabled(moveTo == date)
                    }
                }
            }
            .padding(12)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
        }
    }

    /// The date's sessions, each opening natively, with what it counts toward (ProgramDaySessionRow).
    @ViewBuilder private func sessions(programId: String, info: JSONValue?) -> some View {
        section("Sessions")
        let rows = info?["sessions"]?.array ?? model.completedSessions(on: date)
        let canEdit = info?["can_edit_credits"]?.bool == true
        if rows.isEmpty { Text("No sessions.").font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted) }
        ForEach(Array(rows.enumerated()), id: \.offset) { _, session in
            let actions = ProgramCalendarModel.creditActions(session, canEdit: canEdit)
            HStack {
                Button {
                    if let id = session["id"]?.string { path.append(.session(rootId: model.rootId, sessionId: id)) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session["template"]?["name"]?.string ?? session["template_name"]?.string ?? session["name"]?.string ?? "Session")
                            .font(Metric.font(size: 14, weight: .semibold)).foregroundStyle(Palette.success)
                        if session["excluded"]?.bool == true {
                            Text("Doesn’t count toward this day").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
                        } else if let relation = session["relation"]?.string, relation == "off_plan" {
                            Text("Off plan").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                if !actions.isEmpty, let sessionId = session["id"]?.string {
                    Menu {
                        ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                            Button(action.label) {
                                run {
                                    try await model.setCredit(programId: programId, date: date, sessionId: sessionId,
                                                              disposition: action.disposition, templateId: action.templateId)
                                    await reload()
                                }
                            }
                        }
                    } label: { Image(systemName: "ellipsis").frame(width: 44, height: 32).contentShape(Rectangle()) }
                    .accessibilityLabel("Session credit")
                }
            }
            .padding(12)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
        }
    }

    /// ProgramDateNotes and its composer.
    @ViewBuilder private func notes(programId: String, info: JSONValue?) -> some View {
        let notes = info?["notes"]?.array ?? []
        section(notes.isEmpty ? "Notes" : "Notes (\(notes.count))")
        ForEach(Array(notes.enumerated()), id: \.offset) { _, entry in
            HStack(alignment: .top) {
                Text(entry["content"]?.string ?? "").font(Metric.font(size: 13)).foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button {
                    if let id = entry["id"]?.string { run { try await model.deleteNote(id); await reload() } }
                } label: { Image(systemName: "xmark").font(.system(size: 11)).foregroundStyle(Palette.textMuted).frame(width: 32, height: 32) }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete note")
            }
            .padding(10)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
        }
        HStack(spacing: 8) {
            TextField("Add a note for \(model.shortDate(date))…", text: $note, axis: .vertical)
                .inputFont(14).lineLimit(1...4)
                .padding(10)
                .background(Palette.input, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
            Button {
                let content = note
                note = ""
                run { try await model.addDateNote(programId: programId, date: date, content: content); await reload() }
            } label: {
                Image(systemName: "arrow.up").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.brand)
                    .frame(width: 38, height: 38)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Add note")
        }
    }

    /// Outside any program: just the completed sessions from the feed.
    @ViewBuilder private var completedFromFeed: some View {
        ForEach(Array(model.completedSessions(on: date).enumerated()), id: \.offset) { _, session in
            Button {
                if let id = session["id"]?.string { path.append(.session(rootId: model.rootId, sessionId: id)) }
            } label: {
                Text(session["template_name"]?.string ?? session["name"]?.string ?? "Session")
                    .font(Metric.font(size: 14, weight: .semibold)).foregroundStyle(Palette.success)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
        }
    }
}

@MainActor
private func sidebarButton(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(title).font(Metric.font(size: 13, weight: .medium)).foregroundStyle(Palette.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border, lineWidth: 1))
    }
    .buttonStyle(.plain)
}

/// ProgramMobileSidePane: Overview (adherence, streaks, programs & blocks) and Goals tabs.
struct ProgramSidebarSheet: View {
    let model: ProgramCalendarModel
    @Binding var path: [Route]
    let edit: (ProgramSheet) -> Void
    let close: () -> Void
    @State private var tab = "overview"

    private var adherenceStats: (completed: Int, scheduled: Int, streak: Int) {
        let statuses = model.weeks.flatMap { $0 }.map { ($0.date, model.status(on: $0.date)) }
        let completed = statuses.filter { $0.1 == .complete }.count
        let missed = statuses.filter { $0.1 == .missed }.count
        let total = completed + missed
        var streak = 0
        for (_, status) in statuses.reversed() {
            if status == .complete { streak += 1 }
            else if status == .missed { break }
        }
        return (completed, total, streak)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Programs").font(Metric.font(size: 16, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                        .frame(width: 32, height: 32)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border, lineWidth: 1))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 6)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
            ToggleTabs(items: [("overview", "Overview"), ("goals", "Goals")], value: $tab)
                .padding(.horizontal, 16).padding(.top, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if tab == "goals" {
                        let program = model.displayProgram
                        let ids = Set((program?["goal_ids"]?.array ?? []).compactMap(\.string))
                        let linked = model.goals.filter { ids.contains($0["id"]?.string ?? "") }
                        if linked.isEmpty {
                            Text("No goals attached to this program yet.").font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
                        } else {
                            ForEach(linked, id: \.self) { goal in
                                Button {
                                    if let gid = goal["id"]?.string {
                                        close()
                                        path.append(.goal(rootId: model.rootId, goalId: gid))
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: goal["completed"]?.bool == true ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(goal["completed"]?.bool == true ? Palette.success : Palette.textMuted)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(goal["name"]?.string ?? "Goal").font(Metric.font(size: 14, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                                            if let dl = goal["deadline"]?.string, !dl.isEmpty {
                                                Text("Due \(String(dl.prefix(10)))").font(Metric.font(size: 11)).foregroundStyle(Palette.textMuted)
                                            }
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(Palette.textMuted)
                                    }
                                    .padding(10)
                                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } else {
                    let stats = adherenceStats
                    let pct = stats.scheduled > 0 ? Int(round(Double(stats.completed) / Double(stats.scheduled) * 100)) : 0
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("ADHERENCE").font(Metric.font(size: 10, weight: .bold)).foregroundStyle(Palette.textMuted)
                            Text("\(pct)%").font(Metric.font(size: 18, weight: .bold)).foregroundStyle(Palette.success)
                            Text("\(stats.completed)/\(stats.scheduled) days").font(Metric.font(size: 11)).foregroundStyle(Palette.textMuted)
                        }
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("STREAK").font(Metric.font(size: 10, weight: .bold)).foregroundStyle(Palette.textMuted)
                            Text("\(stats.streak)d").font(Metric.font(size: 18, weight: .bold)).foregroundStyle(Palette.warning)
                            Text("Completed run").font(Metric.font(size: 11)).foregroundStyle(Palette.textMuted)
                        }
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border))
                    }
                    if model.programs.isEmpty {
                        Text("No programs this month.").font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
                    }
                    ForEach(Array(model.programs.enumerated()), id: \.offset) { _, program in
                        let id = program["id"]?.string
                        VStack(alignment: .leading, spacing: 8) {
                            Text(program["name"]?.string ?? "").font(Metric.font(size: 16, weight: .bold)).foregroundStyle(Palette.textPrimary)
                            Text("\(String((program["start_date"]?.string ?? "").prefix(10))) – \(String((program["end_date"]?.string ?? "").prefix(10)))")
                                .font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
                            ForEach(Array(model.blocks.filter { $0["program_id"]?.string == id }.enumerated()), id: \.offset) { _, block in
                                Button { if let id { edit(.block(programId: id, block: block, start: nil, end: nil)) } } label: {
                                HStack {
                                    Text(block["name"]?.string ?? "").font(Metric.font(size: 14, weight: .medium)).foregroundStyle(Palette.textPrimary)
                                    Spacer()
                                    Text("\(block["start_date"]?.string ?? "") – \(block["end_date"]?.string ?? "")")
                                        .font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
                                }
                                .padding(10)
                                .background(ColorMix("color-brand-primary", 10, "color-bg-card"), in: RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint("Edit block")
                            }
                            if let id {
                                HStack(spacing: 8) {
                                    sidebarButton("+ Add Block") { edit(.block(programId: id, block: nil, start: nil, end: nil)) }
                                    sidebarButton("+ Program Day") { edit(.day(programId: id, day: nil)) }
                                }
                                ForEach(Array((model.syncedProgram(id)?["days"]?.array ?? []).enumerated()), id: \.offset) { _, day in
                                    Button { edit(.day(programId: id, day: day)) } label: {
                                        HStack {
                                            Text(day["name"]?.string ?? "Program day").font(Metric.font(size: 13)).foregroundStyle(Palette.textPrimary)
                                            Spacer()
                                            Image(systemName: "pencil").font(.system(size: 12)).foregroundStyle(Palette.textMuted)
                                        }
                                        .frame(minHeight: 36).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Edit \(day["name"]?.string ?? "program day")")
                                }
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.border, lineWidth: 1))
                    }
                    }
                }
                .padding(16)
            }
        }
    }
}

/// ProgramDaysView: the chosen program day, its empty states, and its dates with their status.
struct ProgramDaysMain: View {
    let model: ProgramCalendarModel
    @Binding var path: [Route]
    var editDay: (JSONValue?) -> Void = { _ in }
    @State private var planDate: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let day = model.selectedDay {
                    Text(day["name"]?.string ?? "Program day").font(Metric.font(size: 20, weight: .semibold))
                        .foregroundStyle(Palette.textPrimary).accessibilityAddTraits(.isHeader)
                    let dates = model.dates(of: day)
                    if !ProgramCalendarModel.isPlannable(day) {
                        empty("No sessions on this day yet", "Add a session template to this program day to plan it.", "Edit day") { editDay(day) }
                    } else if dates.isEmpty {
                        empty("Not scheduled yet", "Give this day weekdays or specific dates in the program to plan its sessions.", "Edit schedule") { editDay(day) }
                    } else {
                        plan(day, dates: dates)
                    }
                } else {
                    empty("No program days yet", "Add a day to the program to plan its sessions.", "New program day") { editDay(nil) }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.appBackground)
    }

    private func empty(_ title: String, _ detail: String, _ action: String, perform: @escaping () -> Void) -> some View {
        VStack(spacing: 10) {
            Text(title).font(Metric.font(size: 18, weight: .semibold)).foregroundStyle(Palette.textPrimary)
            Text(detail).font(Metric.font(size: 15)).foregroundStyle(Palette.textSecondary).multilineTextAlignment(.center)
            Button(action: perform) {
                Text(action).font(Metric.font(size: 15, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 18).frame(minHeight: 40)
                    .background(Palette.brand, in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 8)
    }

    /// PlanOccurrenceStrip, then the chosen date's plans (the next date first, as pickDefaultDate does).
    private func plan(_ day: JSONValue, dates: [String]) -> some View {
        let chosen = planDate.flatMap { dates.contains($0) ? $0 : nil } ?? dates.first { $0 >= model.today } ?? dates.last ?? ""
        return VStack(alignment: .leading, spacing: 12) {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(dates, id: \.self) { date in
                            Button { planDate = date } label: {
                                HStack(spacing: 4) {
                                    if let status = model.status(on: date) { ProgramStatusMark(status: status).scaleEffect(0.8) }
                                    Text(model.shortDate(date)).font(Metric.font(size: 13, weight: date == chosen ? .semibold : .regular))
                                }
                                .foregroundStyle(date == chosen ? ThemeColor("color-text-inverse") : Palette.textPrimary)
                                .padding(.horizontal, 10).frame(minHeight: 34)
                                .background(date == chosen ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(Palette.card), in: Capsule())
                                .overlay(Capsule().strokeBorder(date == chosen ? Palette.brand : Palette.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .id(date)
                            .accessibilityLabel("\(model.longDate(date))\(date == model.today ? ", today" : "")")
                            .accessibilityAddTraits(date == chosen ? .isSelected : [])
                        }
                    }
                }
                .onAppear { reader.scrollTo(chosen, anchor: .center) }
            }
            if let programId = model.displayProgram?["id"]?.string, let dayId = day["id"]?.string, !chosen.isEmpty {
                ProgramDayPlans(model: model, programId: programId, dayId: dayId, date: chosen, availableDates: dates)
            }
        }
    }
}

/// ProgramDaysNavigator: every program day once, in order, with its schedule and templates.
struct ProgramDaysNavigator: View {
    let model: ProgramCalendarModel
    let run: (@escaping () async throws -> Void) -> Void
    let close: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Program Days").font(Metric.font(size: 16, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                        .frame(width: 32, height: 32)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border, lineWidth: 1))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 6)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
            ScrollView {
                VStack(spacing: 8) {
                    let selected = model.selectedDay?["id"]?.string
                    let days = model.programDayDefinitions
                    ForEach(Array(days.enumerated()), id: \.offset) { idx, day in
                        let dates = model.dates(of: day)
                        let counts = Dictionary(grouping: dates.compactMap(model.status(on:)), by: { $0 }).mapValues(\.count)
                        HStack(alignment: .top, spacing: 6) {
                            Button { model.selectedDayId = day["id"]?.string; close() } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(day["name"]?.string ?? "Program day").font(Metric.font(size: 15, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                                    Text(dates.isEmpty ? "Not scheduled" : "\(dates.count) date\(dates.count == 1 ? "" : "s")")
                                        .font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
                                    if !counts.isEmpty {
                                        HStack(spacing: 10) {
                                            ForEach([ProgramCalendarModel.Status.complete, .missed, .rest, .scheduled], id: \.self) { status in
                                                if let count = counts[status] {
                                                    HStack(spacing: 3) { ProgramStatusMark(status: status).scaleEffect(0.8); Text("\(count)") }
                                                        .font(Metric.font(size: 12)).foregroundStyle(Palette.textSecondary)
                                                }
                                            }
                                        }
                                    }
                                    let templates = (day["templates"]?.array ?? []).compactMap { $0["name"]?.string }
                                    if !templates.isEmpty {
                                        Text(templates.joined(separator: " · ")).font(Metric.font(size: 12)).foregroundStyle(Palette.textSecondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            if let programId = model.displayProgram?["id"]?.string, let dayId = day["id"]?.string {
                                Menu {
                                    if idx > 0 {
                                        Button("Move Up") {
                                            run {
                                                var ids = days.compactMap { $0["id"]?.string }
                                                ids.swapAt(idx, idx - 1)
                                                _ = try await OnlineAction.send(app, "PUT", "\(model.rootId)/programs/\(programId)/days/reorder",
                                                                                body: ["day_ids": .array(ids.map(JSONValue.string))])
                                                await app.syncNow()
                                            }
                                        }
                                    }
                                    if idx < days.count - 1 {
                                        Button("Move Down") {
                                            run {
                                                var ids = days.compactMap { $0["id"]?.string }
                                                ids.swapAt(idx, idx + 1)
                                                _ = try await OnlineAction.send(app, "PUT", "\(model.rootId)/programs/\(programId)/days/reorder",
                                                                                body: ["day_ids": .array(ids.map(JSONValue.string))])
                                                await app.syncNow()
                                            }
                                        }
                                    }
                                    Button("Duplicate Day") {
                                        run {
                                            var copy = ProgramCalendarModel.DayValues(day: day)
                                            copy.name = "\(copy.name) (Copy)"
                                            copy.weekdays = []
                                            copy.dates = []
                                            try await model.saveDay(programId: programId, dayId: nil, values: copy)
                                        }
                                    }
                                } label: {
                                    Image(systemName: "ellipsis").foregroundStyle(Palette.textMuted).frame(width: 32, height: 32)
                                }
                                .accessibilityLabel("Day options for \(dayId)")
                            }
                        }
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(day["id"]?.string == selected ? AnyShapeStyle(ColorMix("color-brand-primary", 10, "color-bg-card")) : AnyShapeStyle(Palette.card),
                                    in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(day["id"]?.string == selected ? Palette.brand : Palette.border, lineWidth: 1))
                        .accessibilityAddTraits(day["id"]?.string == selected ? .isSelected : [])
                    }
                }
                .padding(16)
            }
        }
    }
}
