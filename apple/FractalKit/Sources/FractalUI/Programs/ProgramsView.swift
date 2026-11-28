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

    var body: some View {
        GeometryReader { screen in
            let full = screen.size.height
            VStack(spacing: 0) {
                ZStack {
                    VStack(spacing: 0) {
                        AppHeader(model: HeaderModel(app: app, rootId: model.rootId), current: .programs, path: $path)
                        toolbar
                        if model.showingDays {
                            ProgramDaysMain(model: model, path: $path)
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
                            ProgramDaysNavigator(model: model) { sidebar = false }
                        } else if sidebar {
                            ProgramSidebarSheet(model: model) { sidebar = false }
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
            Button { path.append(.web("/\(model.rootId)/programs")) } label: {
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
        let inProgram = model.program(on: day.date) != nil
        let today = day.date == model.today
        let status = model.status(on: day.date)
        let chips = model.sessionChips(on: day.date)
        let labels = model.labels(on: day.date)
        let picked = model.selecting && model.selectedDates.contains(day.date)
        return Button { if model.selecting { model.toggle(day.date) } else { model.selectedDate = day.date } } label: {
            VStack(alignment: .trailing, spacing: 4) {
                Text(model.continuous && day.number == 1 ? model.shortMonth(day.date) + " 1" : "\(day.number)")
                    .font(Metric.font(size: 12, weight: today || (model.continuous && day.number == 1) ? .bold : .regular))
                    .foregroundStyle(day.inMonth ? Palette.textPrimary : Palette.textMuted)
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
            .background(inProgram ? AnyShapeStyle(ColorMix("color-brand-primary", 14, "color-bg-card")) : AnyShapeStyle(.clear))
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

/// ProgramDayPane: the day's status (and changing it), what was scheduled, and its sessions.
struct ProgramDaySheet: View {
    let model: ProgramCalendarModel
    let date: String
    @Binding var path: [Route]
    let run: (@escaping () async throws -> Void) -> Void
    let close: () -> Void

    var body: some View {
        let status = model.status(on: date)
        let days = model.programDays(on: date)
        let manual = days.compactMap { $0["manual_status"]?.string }.first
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
                    if let program = model.program(on: date) {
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
                                Button("Mark complete") { run { try await model.setStatus("complete", on: [date]) } }
                                    .disabled(date > model.today)
                                Button("Mark rest") { run { try await model.setStatus("rest", on: [date]) } }
                                if manual != nil {
                                    Button("Use automatic status") { run { try await model.setStatus("automatic", on: [date]) } }
                                }
                            } label: {
                                Text("Change status").font(Metric.font(size: 13, weight: .medium)).foregroundStyle(Palette.brand)
                                    .padding(.horizontal, 10).frame(minHeight: 36)
                                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(ColorMix("color-brand-primary", 55, "color-border"), lineWidth: 1))
                            }
                        }
                        let scheduled = days.flatMap { $0["occurrences"]?.array ?? [] }
                        if !scheduled.isEmpty {
                            section("Scheduled")
                            ForEach(Array(scheduled.enumerated()), id: \.offset) { _, occurrence in
                                Text(occurrence["name"]?.string ?? occurrence["day_name"]?.string ?? "Program day")
                                    .font(Metric.font(size: 14)).foregroundStyle(Palette.textPrimary)
                            }
                        }
                    } else {
                        Text("No program runs on this day.").font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
                    }
                    let sessions = model.completedSessions(on: date)
                    section("Completed sessions")
                    if sessions.isEmpty {
                        Text("No completed sessions.").font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
                    }
                    ForEach(Array(sessions.enumerated()), id: \.offset) { _, session in
                        Button {
                            if let id = session["id"]?.string { path.append(.session(rootId: model.rootId, sessionId: id)) }
                        } label: {
                            HStack {
                                Text(session["template_name"]?.string ?? session["name"]?.string ?? "Session")
                                    .font(Metric.font(size: 14, weight: .semibold)).foregroundStyle(Palette.success)
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.textMuted)
                            }
                            .padding(12)
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
        }
    }

    private func section(_ text: String) -> some View {
        Text(text.uppercased()).font(Metric.font(size: 11, weight: .bold)).tracking(0.6).foregroundStyle(Palette.textMuted)
    }
}

/// ProgramMobileSidePane's overview: each program in view, its dates and its blocks.
struct ProgramSidebarSheet: View {
    let model: ProgramCalendarModel
    let close: () -> Void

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
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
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
                                HStack {
                                    Text(block["name"]?.string ?? "").font(Metric.font(size: 14, weight: .medium)).foregroundStyle(Palette.textPrimary)
                                    Spacer()
                                    Text("\(block["start_date"]?.string ?? "") – \(block["end_date"]?.string ?? "")")
                                        .font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
                                }
                                .padding(10)
                                .background(ColorMix("color-brand-primary", 10, "color-bg-card"), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.border, lineWidth: 1))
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

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let day = model.selectedDay {
                    Text(day["name"]?.string ?? "Program day").font(Metric.font(size: 20, weight: .semibold))
                        .foregroundStyle(Palette.textPrimary).accessibilityAddTraits(.isHeader)
                    let dates = model.dates(of: day)
                    if !ProgramCalendarModel.isPlannable(day) {
                        empty("No sessions on this day yet", "Add a session template to this program day to plan it.", "Edit day")
                    } else if dates.isEmpty {
                        empty("Not scheduled yet", "Give this day weekdays or specific dates in the program to plan its sessions.", "Edit schedule")
                    } else {
                        plan(day, dates: dates)
                    }
                } else {
                    empty("No program days yet", "Add a day to the program to plan its sessions.", "Program Options")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.appBackground)
    }

    private func empty(_ title: String, _ detail: String, _ action: String) -> some View {
        VStack(spacing: 10) {
            Text(title).font(Metric.font(size: 18, weight: .semibold)).foregroundStyle(Palette.textPrimary)
            Text(detail).font(Metric.font(size: 15)).foregroundStyle(Palette.textSecondary).multilineTextAlignment(.center)
            // The day editor isn't native yet (apple/PARITY.md): it opens on the web.
            Button { path.append(.web("/\(model.rootId)/programs")) } label: {
                Text(action).font(Metric.font(size: 15, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 18).frame(minHeight: 40)
                    .background(Palette.brand, in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 8)
    }

    /// The day's templates, then its dates, the next one first, each with its status.
    private func plan(_ day: JSONValue, dates: [String]) -> some View {
        let templates = day["templates"]?.array ?? []
        let next = dates.first { $0 >= model.today } ?? dates.last
        return VStack(alignment: .leading, spacing: 12) {
            Text("SESSIONS").font(Metric.font(size: 11, weight: .bold)).tracking(0.6).foregroundStyle(Palette.textMuted)
            ForEach(Array(templates.enumerated()), id: \.offset) { _, template in
                Text(template["name"]?.string ?? "Session").font(Metric.font(size: 15, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
            }
            Text("DATES").font(Metric.font(size: 11, weight: .bold)).tracking(0.6).foregroundStyle(Palette.textMuted)
            ForEach(dates, id: \.self) { date in
                Button { model.showingDays = false; model.selectedDate = date } label: {
                    HStack(spacing: 8) {
                        if let status = model.status(on: date) { ProgramStatusMark(status: status).frame(width: 18) }
                        Text(model.longDate(date)).font(Metric.font(size: 14, weight: date == next ? .semibold : .regular))
                            .foregroundStyle(Palette.textPrimary)
                        Spacer()
                        if date == model.today { Text("Today").font(Metric.font(size: 12, weight: .semibold)).foregroundStyle(Palette.brand) }
                    }
                    .padding(.vertical, 8).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// ProgramDaysNavigator: every program day once, in order, with its schedule and templates.
struct ProgramDaysNavigator: View {
    let model: ProgramCalendarModel
    let close: () -> Void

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
                    ForEach(Array(model.programDayDefinitions.enumerated()), id: \.offset) { _, day in
                        let dates = model.dates(of: day)
                        let counts = Dictionary(grouping: dates.compactMap(model.status(on:)), by: { $0 }).mapValues(\.count)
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
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(day["id"]?.string == selected ? AnyShapeStyle(ColorMix("color-brand-primary", 10, "color-bg-card")) : AnyShapeStyle(Palette.card),
                                        in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(day["id"]?.string == selected ? Palette.brand : Palette.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(day["id"]?.string == selected ? .isSelected : [])
                    }
                }
                .padding(16)
            }
        }
    }
}
