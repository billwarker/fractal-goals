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
                        ScrollView {
                            VStack(spacing: 12) {
                                navigation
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
                    }
                    BottomSheet(isPresented: Binding(get: { model.selectedDate != nil || sidebar },
                                                     set: { if !$0 { model.selectedDate = nil; sidebar = false } }),
                                height: min(full * 0.82, 760, full - 56)) {
                        if let date = model.selectedDate {
                            ProgramDaySheet(model: model, date: date, path: $path, run: run) { model.selectedDate = nil }
                        } else if sidebar {
                            ProgramSidebarSheet(model: model) { sidebar = false }
                        }
                    }
                }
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
        .background(Palette.appBackground)
        .task { await model.load() }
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
                       value: Binding(get: { "calendar" }, set: { value in
                           // Not native yet (apple/PARITY.md): the Days view opens on the web.
                           if value == "days" { path.append(.web("/\(model.rootId)/programs?view=days")) }
                       }))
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
            Spacer()
        }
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
            ForEach(Array(model.weeks.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(week) { day in cell(day).zIndex(model.labels(on: day.date).isEmpty ? 0 : 1) }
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
        return Button { model.selectedDate = day.date } label: {
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(day.number)").font(Metric.font(size: 12, weight: today ? .bold : .regular))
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
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(model.longDate(day.date)), \(ProgramCalendarModel.statusLabel(status))\(chips.isEmpty ? "" : ", \(chips.count) sessions")")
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
