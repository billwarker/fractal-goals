import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// ProgramCalendarPage.module.css and ProgramCalendarView.module.css one-off sizes.
private enum ProgramsWeb {
    static let none: CGFloat = 0
    static let hairline: CGFloat = 1
    static let touchTarget: CGFloat = 44
    static let footerButtonHeight: CGFloat = 46
    static let bulkButtonHeight: CGFloat = 40
    static let footerRadius: CGFloat = 6
    static let titleFontSize: CGFloat = 20
    static let borderRule: CGFloat = 3
    static let toolbarGap: CGFloat = 6
    static let navPadding: CGFloat = 10
    static let checkSize: CGFloat = 16
    static let weekdayHeight: CGFloat = 26
    static let cellMinHeight: CGFloat = 86
    static let cellPadding: CGFloat = 3
    static let cellGap: CGFloat = 3
    static let statusMarkHeight: CGFloat = 22
    static let sessionChipHeight: CGFloat = 18
    static let chipFontSize: CGFloat = 10
    static let tinyFontSize: CGFloat = 8
    static let streakFontSize: CGFloat = 9
    static let streakLineHeight: CGFloat = 2
    static let disabledOpacity: Double = 0.5
    static let emptyBucketOpacity: Double = 0.55
    static let subtleBorderOpacity: Double = 0.6
    static let collapseClearance: CGFloat = 78
    static let sectionGap: CGFloat = 10
    static let cardPad: CGFloat = 14
    static let actionGap: CGFloat = 14
    static let actionButtonHeight: CGFloat = 32
    static let compactButtonHeight: CGFloat = 34
    static let sidebarButtonHeight: CGFloat = 38
    static let collapseHeight: CGFloat = 36
    static let iconSm: CGFloat = 11
    static let iconMd: CGFloat = 12
    static let iconLg: CGFloat = 13
    static let iconXl: CGFloat = 14
    static let iconTargetSm: CGFloat = 28
    static let iconTargetW: CGFloat = 30
    static let iconTargetMd: CGFloat = 32
    static let blockActionSide: CGFloat = 40 // web: client/src/components/programs/ProgramBlocksPanel.module.css .iconButton
    static let statPadV: CGFloat = 13.5 // web: client/src/components/programs/ProgramOverview.module.css .cell
    static let statValueSize: CGFloat = 17
    static let connectorWidth: CGFloat = 18
    static let connectorHeight: CGFloat = 24
    static let emptyButtonPadH: CGFloat = 18
    static let weekStripHeight: CGFloat = 28
    static let dateChipGap: CGFloat = 5
    static let dropdownWidth: CGFloat = 300
    static let restHex = "#a99cff"
    static let scheduledHex = "#69a9ff"
    static let defaultBlockHex = "#3A86FF"
}

/// pages/ProgramCalendarPage.jsx at phone width: Calendar | Days and Program Options, the month's
/// navigation, the calendar of programs, blocks, completed sessions and day statuses, and the sheet a
/// day (or Show Sidebar) opens.
struct ProgramsView: View {
    @State var model: ProgramCalendarModel
    @Binding var path: [Route]
    @Environment(AppModel.self) private var app
    @State private var sidebar = false
    @State private var sidebarTab = "details"
    @State private var failure: String?
    @State private var sheet: ProgramSheet?

    var body: some View {
        GeometryReader { screen in
            let full = screen.size.height
            VStack(spacing: ProgramsWeb.none) {
                ZStack {
                    VStack(spacing: ProgramsWeb.none) {
                        AppHeader(model: app.header(rootId: model.rootId), current: .programs, path: $path)
                        toolbar
                        if model.showingDays {
                            ProgramDaysMain(model: model, path: $path) { day in
                                if let id = model.displayProgram?["id"]?.string { sheet = .day(programId: id, day: day) }
                            }
                        } else {
                        ScrollViewReader { reader in
                        ScrollView {
                            VStack(spacing: Metric.spacing("md")) {
                                navigation
                                if model.selecting, let label = model.selectionLabel {
                                    Text(label).font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.brand)
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                }
                                if model.stale {
                                    Text("Showing what this phone kept. Connect to refresh.").font(Metric.font("xs"))
                                        .foregroundStyle(Palette.textMuted)
                                }
                                if let failure = model.failure, model.feed == nil {
                                    Text(failure).font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
                                }
                                Text(model.title).font(Metric.font(size: ProgramsWeb.titleFontSize, weight: .bold)).foregroundStyle(Palette.textPrimary)
                                    .accessibilityAddTraits(.isHeader)
                                ProgramMonthGrid(model: model)
                            }
                            .padding(Metric.spacing("md"))
                            .background(Palette.card)
                            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.borderRule) }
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
                            ProgramDaysNavigator(model: model, path: $path, tab: $sidebarTab, edit: { sheet = $0 }, run: run) { sidebar = false }
                        } else if sidebar {
                            ProgramSidebarSheet(model: model, path: $path, tab: $sidebarTab, edit: { sheet = $0 }, run: run) { sidebar = false }
                        }
                    }
                }
                if model.selecting && !model.selectedDates.isEmpty {
                    bulkBar
                } else if model.selectedDate == nil && !sidebar {
                Button { withAnimation(.easeOut(duration: 0.25)) { sidebar.toggle() } } label: {
                    Text("Show Sidebar").font(Metric.font("md", weight: .medium)).foregroundStyle(Palette.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: ProgramsWeb.footerButtonHeight)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
                        .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(EdgeInsets(top: Metric.spacing("sm"), leading: Metric.spacing("md"),
                                    bottom: Metric.spacing("md"), trailing: Metric.spacing("md")))
                .background(ThemeColor("color-bg-sidebar"))
                .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline) }
                }
            }
        }
        .background(Palette.appBackground)
        .task { await model.load() }
        // Speed tests: the page's content is on screen (Perf.mark("page") in UITestControl).
        .onChange(of: model.feed != nil, initial: true) { _, ready in
            if ready {
                DispatchQueue.main.async { Perf.finish("page") }
            }
        }
        .fgModal(item: $sheet) { which in
            switch which {
            case .options:
                ProgramOptionsSheet(model: model, open: { next in sheet = next },
                                    planEvent: { model.selecting = true },
                                    showProgram: { program in
                                        model.goTo(String((program["start_date"]?.string ?? "").prefix(10)))
                                    },
                                    showGoals: {
                                        sheet = nil
                                        sidebarTab = "goals"
                                        withAnimation(.easeOut(duration: 0.25)) { sidebar = true }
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
        HStack(spacing: Metric.spacing("md")) {
            ToggleTabs(items: [("calendar", "Calendar"), ("days", "Days")],
                       value: Binding(get: { model.showingDays ? "days" : "calendar" }, set: { model.showingDays = $0 == "days" }), size: .header)
            Button { sheet = .options } label: {
                Text("Program Options").font(Metric.font("md", weight: .medium)).foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)
                    .padding(.horizontal, Metric.spacing("md")).frame(minHeight: ProgramsWeb.touchTarget)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Metric.spacing("md")).padding(.vertical, Metric.spacing("md"))
        .background(Palette.appBackground)
    }

    /// ProgramCalendarToolbar: ‹ › Today.
    private var navigation: some View {
        HStack(spacing: ProgramsWeb.toolbarGap) {
            navButton("‹", label: "Previous month") { model.move(by: -1) }
            navButton("›", label: "Next month") { model.move(by: 1) }
            navButton("Today", label: "Today") { model.goToToday() }
            Button { model.continuous.toggle() } label: {
                HStack(spacing: ProgramsWeb.toolbarGap) {
                    PickerCheck(checked: model.continuous).scaleEffect(0.8).frame(width: ProgramsWeb.checkSize, height: ProgramsWeb.checkSize)
                    Text("Continuous").font(Metric.font("md", weight: .medium)).foregroundStyle(Palette.textSecondary)
                        .lineLimit(1).fixedSize()
                }
                .frame(minHeight: ProgramsWeb.touchTarget).padding(.horizontal, Metric.spacing("xs")).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(model.continuous ? .isSelected : [])
            Spacer(minLength: 0)
            Button { model.selecting.toggle() } label: {
                Text(model.selecting ? "Selecting" : "Select Days").font(Metric.font("sm", weight: .medium))
                    .foregroundStyle(model.selecting ? ThemeColor("color-text-inverse") : Palette.textSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, ProgramsWeb.navPadding).frame(minHeight: ProgramsWeb.touchTarget)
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
        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            Text("\(count) selected\(scheduled.count != count ? " · \(scheduled.count) scheduled" : "")")
                .font(Metric.font("sm", weight: .bold)).foregroundStyle(Palette.textPrimary)
            HStack(spacing: ProgramsWeb.toolbarGap) {
                bulkButton("Complete", .complete, enabled: !scheduled.isEmpty && !future) { run { try await model.applyToSelection("complete") } }
                bulkButton("Rest", .rest, enabled: !scheduled.isEmpty) { run { try await model.applyToSelection("rest") } }
                bulkButton("Automatic", .scheduled, enabled: !scheduled.isEmpty) { run { try await model.applyToSelection("automatic") } }
                bulkButton("Cancel", nil, enabled: true) { model.selecting = false }
            }
            HStack(spacing: ProgramsWeb.toolbarGap) {
                bulkButton("+ Add Block", nil, enabled: model.selectedProgramId != nil) {
                    let dates = model.selectedDates.sorted()
                    if let id = model.selectedProgramId { sheet = .block(programId: id, block: nil, start: dates.first, end: dates.last) }
                }
                bulkButton("Plan event…", nil, enabled: true) { sheet = .period(nil, dates: model.selectedDates.sorted()) }
            }
            if future {
                Text("Future days cannot be marked complete; Rest or Automatic remains available.")
                    .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            }
        }
        .padding(EdgeInsets(top: ProgramsWeb.navPadding, leading: Metric.spacing("md"),
                            bottom: Metric.spacing("md"), trailing: Metric.spacing("md")))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ThemeColor("color-bg-sidebar"))
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    private func bulkButton(_ title: String, _ status: ProgramCalendarModel.Status?, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Metric.spacing("xs")) {
                if let status { ProgramStatusMark(status: status, size: .sm) }
                Text(title).font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.textPrimary)
            }
            .frame(maxWidth: .infinity, minHeight: ProgramsWeb.bulkButtonHeight)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled).opacity(enabled ? 1 : ProgramsWeb.disabledOpacity)
    }

    private func navButton(_ title: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                .frame(minWidth: ProgramsWeb.touchTarget, minHeight: ProgramsWeb.touchTarget)
                .padding(.horizontal, title.count > 1 ? ProgramsWeb.navPadding : 0)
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
        VStack(spacing: ProgramsWeb.none) {
            HStack(spacing: ProgramsWeb.none) {
                ForEach(["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], id: \.self) { name in
                    Text(name).font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.brand)
                        .frame(maxWidth: .infinity, minHeight: ProgramsWeb.weekdayHeight)
                        .overlay(alignment: .trailing) { Rectangle().fill(Palette.border).frame(width: ProgramsWeb.hairline) }
                }
            }
            .overlay(Rectangle().strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
            ForEach(Array(model.weeks.enumerated()), id: \.offset) { index, week in
                HStack(spacing: ProgramsWeb.none) {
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
        let streak = model.streakLink(on: day.date)
        let cellBg = tint.map { ColorMix(.hex($0), scheme == .dark ? 32 : 18, "color-bg-card").color(dark: scheme == .dark) }
            ?? Palette.card.color(dark: scheme == .dark)
        return Button { if model.selecting { model.toggle(day.date) } else { model.selectedDate = day.date } } label: {
            VStack(alignment: .trailing, spacing: Metric.spacing("xs")) {
                HStack(spacing: Metric.spacing("2xs")) {
                    if hasDeadline {
                        Image(systemName: "flag.fill").font(.system(size: ProgramsWeb.tinyFontSize)).foregroundStyle(Palette.danger)
                    }
                    Spacer(minLength: 0)
                    Text(model.continuous && day.number == 1 ? model.shortMonth(day.date) + " 1" : "\(day.number)")
                        .font(Metric.font("xs", weight: today || (model.continuous && day.number == 1) ? .bold : .regular))
                        .foregroundStyle(day.inMonth ? Palette.textPrimary : Palette.textMuted)
                        .padding(.horizontal, streak != nil ? Metric.spacing("2xs") : 0)
                        .background(streak != nil ? cellBg : .clear)
                }
                .overlay {
                    if let streak {
                        streakOverlay(streak)
                    }
                }
                if let periodName {
                    Text(periodName).font(Metric.font(size: ProgramsWeb.tinyFontSize, weight: .semibold)).foregroundStyle(Palette.brand)
                        .lineLimit(1).padding(.horizontal, ProgramsWeb.cellPadding)
                        .background(ColorMix("color-brand-primary", 14, "transparent"), in: Capsule())
                }
                VStack(spacing: ProgramsWeb.cellGap) {
                    if let status {
                        ProgramStatusMark(status: status, size: .sm)
                            .frame(maxWidth: .infinity, minHeight: ProgramsWeb.statusMarkHeight)
                            .background(ColorMix("color-text-muted", 8, "transparent"), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    }
                    ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                        let color = chip.color.map { Color(hex: $0) } ?? Palette.brand.color(dark: false)
                        Text(chip.title).font(Metric.font(size: ProgramsWeb.chipFontSize, weight: .bold))
                            .foregroundStyle(chip.quick ? AnyShapeStyle(Palette.textPrimary) : AnyShapeStyle(color))
                            .lineLimit(1).truncationMode(.tail)
                            .padding(.horizontal, Metric.spacing("xs"))
                            .frame(maxWidth: .infinity, minHeight: ProgramsWeb.sessionChipHeight)
                            .overlay { if !chip.quick { RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(color, lineWidth: 1) } }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(ProgramsWeb.cellPadding)
            // Block and program names run on into the next days, as the calendar's labels do.
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: Metric.spacing("xs")) {
                    ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                        Text(label.text).font(Metric.font(size: ProgramsWeb.chipFontSize, weight: label.program ? .semibold : .regular))
                            .italic(!label.program).foregroundStyle(Palette.textSecondary)
                    }
                }
                .fixedSize()
                .padding(.leading, ProgramsWeb.cellPadding).padding(.bottom, Metric.spacing("md"))
            }
            .frame(maxWidth: .infinity, minHeight: ProgramsWeb.cellMinHeight, alignment: .top)
            // --program-calendar-color-weight: 18% light, 32% dark, over the card.
            .background(tint.map { AnyShapeStyle(ColorMix(.hex($0), scheme == .dark ? 32 : 18, "color-bg-card")) } ?? AnyShapeStyle(.clear))
            .overlay(Rectangle().strokeBorder(Palette.border.opacity(ProgramsWeb.subtleBorderOpacity), lineWidth: 0.5))
            .overlay { if today { Rectangle().strokeBorder(Palette.brand, lineWidth: 2) } }
            .overlay { if picked { Rectangle().fill(ColorMix("color-brand-primary", 22, "transparent")).overlay(Rectangle().strokeBorder(Palette.brand, lineWidth: 2)) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(model.longDate(day.date)), \(ProgramCalendarModel.statusLabel(status))\(chips.isEmpty ? "" : ", \(chips.count) sessions")")
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    /// Green streak chain line matching ProgramCalendarView.module.css: solid across start/member,
    /// dashed across bridge days, and ending with a compact "3d" label on the last day of the run.
    @ViewBuilder private func streakOverlay(_ streak: ProgramCalendarModel.StreakLink) -> some View {
        let green = Palette.success.color(dark: scheme == .dark)
        GeometryReader { geo in
            let y = geo.size.height / 2
            let w = geo.size.width
            switch streak.role {
            case "start":
                Path { p in
                    p.move(to: CGPoint(x: w * 0.5, y: y))
                    p.addLine(to: CGPoint(x: w + 4, y: y))
                }
                .stroke(green, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            case "member", "middle":
                Path { p in
                    p.move(to: CGPoint(x: -4, y: y))
                    p.addLine(to: CGPoint(x: w + 4, y: y))
                }
                .stroke(green, lineWidth: 2)
            case "bridge":
                Path { p in
                    p.move(to: CGPoint(x: -4, y: y))
                    p.addLine(to: CGPoint(x: w + 4, y: y))
                }
                .stroke(green, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
            case "end":
                HStack(spacing: ProgramsWeb.cellGap) {
                    Rectangle().fill(green).frame(height: ProgramsWeb.streakLineHeight)
                    if streak.runLength > 1 {
                        Text("\(streak.runLength)d")
                            .font(Metric.font(size: ProgramsWeb.streakFontSize, weight: .bold))
                            .foregroundStyle(green)
                            .fixedSize()
                    }
                }
                .frame(width: max(0, w - 18), alignment: .leading)
                .position(x: max(0, w - 18) / 2 - 2, y: y)
            default:
                EmptyView()
            }
        }
        .allowsHitTesting(false)
    }
}

/// ProgramDayStatusMark: ✓ met, ✗ missed, a moon for rest, a blue circle while scheduled.
/// ProgramDayStatusMark: a check when met, an X when missed, a moon for rest, a blue ring while scheduled.
/// The web sets the check and X in `system-ui`, which on an iPhone is the system font.
/// @web programs/ProgramDayStatusMark
struct ProgramStatusMark: View {
    enum Size { case sm, md }

    let status: ProgramCalendarModel.Status
    var size: Size = .md

    var body: some View {
        // ProgramDayStatusMark.module.css: sm 14pt in 13pt type, md 21pt in 20pt type.
        let side: CGFloat = size == .sm ? 14 : 21
        Group {
            switch status {
            case .complete: Text("✓").font(.system(size: side - 1, weight: .semibold)).foregroundStyle(Palette.success)
            case .missed: Text("✗").font(.system(size: side - 1, weight: .semibold)).foregroundStyle(Palette.danger)
            case .rest: RestMoon().foregroundStyle(Self.restColor)
            case .scheduled:
                Circle().strokeBorder(Self.scheduledColor, lineWidth: size == .sm ? 1.5 : 2).frame(width: side * 0.81, height: side * 0.81)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    /// The web's rest lavender, mixed toward the secondary text colour, and its scheduled blue.
    static let restColor = ColorMix(.hex(ProgramsWeb.restHex), 78, "color-text-secondary")
    static let scheduledColor = Color(hex: ProgramsWeb.scheduledHex)

    /// RestMoon: a filled crescent and two stroked z's in a 24-unit box.
    private struct RestMoon: View {
        var body: some View {
            GeometryReader { box in
                let scale = CGAffineTransform(scaleX: box.size.width / 24, y: box.size.height / 24)
                ZStack {
                    SVGPath.parse("M10.92 5.12A8.5 8.5 0 1 0 17.78 15.41A6.2 6.2 0 0 1 10.92 5.12Z").applying(scale).fill()
                    SVGPath.parse("M14 8.5h3.5l-3.5 4h3.5M19 3.5h2.5l-2.5 3h2.5").applying(scale)
                        .stroke(style: StrokeStyle(lineWidth: 1.8 * box.size.width / 24, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }
}

/// ProgramDayPane: centered date + block header with Collapse button, unified occurrence cards with
/// completion counts, credited sessions (Start/End/duration + credit menu), View/Edit plan link,
/// Move day / Remove from this date actions, and a docked quick-note composer footer.
struct ProgramDaySheet: View {
    let model: ProgramCalendarModel
    let date: String
    @Binding var path: [Route]
    let run: (@escaping () async throws -> Void) -> Void
    let close: () -> Void
    @State private var detail: CachedRead?
    @State private var moving: String?
    @State private var moveTo = ""
    @State private var confirmingRemove: String?
    @State private var showingStatusPopover = false
    @Environment(\.colorScheme) private var scheme
    @Environment(AppModel.self) private var app

    private var programId: String? { model.program(on: date)?["id"]?.string }

    var body: some View {
        let status = model.status(on: date)
        let days = model.programDays(on: date)
        let manual = days.compactMap { $0["manual_status"]?.string }.first
        let info = detail?.value?["detail"]
        let blockName = model.block(on: date)?["name"]?.string

        VStack(spacing: ProgramsWeb.none) {
            ZStack {
                VStack(spacing: Metric.spacing("2xs")) {
                    Text(model.longDate(date))
                        .font(Metric.font("lg", weight: .semibold))
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.88)
                    if let blockName, !blockName.isEmpty {
                        Text(blockName)
                            .font(Metric.font("xs", weight: .semibold))
                            .foregroundStyle(Palette.textMuted)
                            .lineLimit(1)
                    }
                }
                .padding(.leading, Metric.spacing("md")).padding(.trailing, ProgramsWeb.collapseClearance)
                HStack {
                    Spacer()
                    Button(action: close) {
                        Text("Collapse")
                            .font(Metric.font("xs", weight: .medium))
                            .foregroundStyle(Palette.textPrimary)
                            .padding(.horizontal, ProgramsWeb.navPadding).frame(minHeight: ProgramsWeb.touchTarget)
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Collapse")
                }
            }
            .padding(Metric.spacing("lg"))
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline) }

            ScrollView {
                VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
                    if let programId {
                        dayContent(programId: programId, info: info, status: status, manual: manual)
                        existingNotes(info: info)
                    } else {
                        Text("No program runs on this day.").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
                        completedFromFeed
                    }
                }
                .padding(EdgeInsets(top: Metric.spacing("lg") + 2, leading: Metric.spacing("lg"),
                                    bottom: Metric.spacing("xl") + Metric.spacing("xs"), trailing: Metric.spacing("lg")))
            }

            if let programId {
                noteComposerFooter(programId: programId)
            }
        }
        .task(id: date) { await reload() }
    }

    /// ProgramDayStatusMenu's dropdown: the day's status, then a button for each status.
    private func dayStatusMenu(manual: String?, occurrences: Int) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            // `<strong>` at 13pt (the 700 renders as DM Sans 600, the heaviest the app loads).
            // The dropdown's own line heights: 1.55 for the title, 1.4 for its notes.
            Text("Day status").font(Metric.font("sm", weight: .semibold)).lineHeight(13, 13 * 1.55).foregroundStyle(Palette.textPrimary)
            Text(manual.map { "Manual \($0)" } ?? "Automatic from completed sessions")
                .font(Metric.font("xs")).lineHeight(12, 12 * 1.4).foregroundStyle(Palette.textSecondary)
            if occurrences > 1 {
                Text("This status applies to every scheduled definition on this date.")
                    .font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
            }
            statusOption("Mark complete", mark: .complete, pressed: manual == "complete", disabled: date > model.today) {
                run { try await model.setStatus("complete", on: [date]); await reload() }
            }
            statusOption("Mark rest", mark: .rest, pressed: manual == "rest") {
                run { try await model.setStatus("rest", on: [date]); await reload() }
            }
            if manual != nil {
                statusOption("Use automatic status", mark: .scheduled, pressed: false) {
                    run { try await model.setStatus("automatic", on: [date]); await reload() }
                }
            }
        }
        .padding(Metric.spacing("md") + 1)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
        .modifier(TokenShadow("shadow-lg"))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Day status options")
    }

    /// One `.dayStatusDropdown button`: the status's mark and its name, 44pt tall on phones.
    private func statusOption(_ title: String, mark: ProgramCalendarModel.Status, pressed: Bool, disabled: Bool = false,
                              action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metric.radius("sm"))
        return Button {
            showingStatusPopover = false
            action()
        } label: {
            HStack(spacing: ProgramsWeb.sectionGap) {
                ProgramStatusMark(status: mark)
                Text(title).font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Metric.spacing("md") + 1)
            .frame(minHeight: ProgramsWeb.touchTarget)
            .background(pressed ? AnyShapeStyle(ThemeColor("color-brand-primary-soft")) : AnyShapeStyle(Palette.input), in: shape)
            .overlay(shape.strokeBorder(pressed ? Palette.brand : Palette.border, lineWidth: ProgramsWeb.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        .disabled(disabled)
        .opacity(disabled ? ProgramsWeb.disabledOpacity : 1)
        .accessibilityAddTraits(pressed ? .isSelected : [])
    }

    private func reload() async {
        guard let programId else { return }
        let read = model.makeDayDetail(programId: programId, date: date)
        detail = read
        await read.load()
    }

    private func formatClockTime(_ text: String?) -> String {
        guard let parsed = text.flatMap(SessionCardContent.parseDate) else { return "—" }
        let formatter = DateFormatter()
        formatter.timeZone = model.timeZone
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: parsed)
    }

    private func formatDurationHuman(_ seconds: Double?) -> String? {
        guard let seconds, seconds > 0 else { return nil }
        let totalMinutes = Int((seconds / 60).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 && minutes > 0 {
            return "\(hours) \(hours == 1 ? "hour" : "hours") \(minutes) \(minutes == 1 ? "minute" : "minutes")"
        } else if hours > 0 {
            return "\(hours) \(hours == 1 ? "hour" : "hours")"
        } else if minutes > 0 {
            return "\(minutes) \(minutes == 1 ? "minute" : "minutes")"
        }
        return "< 1 minute"
    }

    @ViewBuilder private func dayContent(programId: String, info: JSONValue?, status: ProgramCalendarModel.Status?, manual: String?) -> some View {
        let occurrences = info?["occurrences"]?.array ?? model.programDays(on: date).flatMap { $0["occurrences"]?.array ?? [] }
        let allSessions = info?["sessions"]?.array ?? model.completedSessions(on: date)
        let sessionsById = Dictionary(uniqueKeysWithValues: allSessions.compactMap { s in s["id"]?.string.map { ($0, s) } })
        let creditedIds = Set(allSessions.filter { $0["relation"]?.string == "credited" }.compactMap { $0["id"]?.string })
        let uncredited = allSessions.filter { !creditedIds.contains($0["id"]?.string ?? "") }
        let canEditCredits = info?["can_edit_credits"]?.bool == true
        let dayRequirements = info?["requirements"]
        let observed = date <= model.today

        if !occurrences.isEmpty {
            ForEach(Array(occurrences.enumerated()), id: \.offset) { index, occurrence in
                occurrenceCard(
                    programId: programId,
                    occurrence: occurrence,
                    index: index,
                    status: status,
                    manual: manual,
                    dayRequirements: dayRequirements,
                    sessionsById: sessionsById,
                    uncredited: index == 0 && observed ? uncredited : [],
                    observed: observed,
                    canEditCredits: canEditCredits
                )
            }
        } else {
            if observed && !uncredited.isEmpty {
                VStack(alignment: .leading, spacing: ProgramsWeb.sectionGap) {
                    Text("Sessions").font(Metric.font("base", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    ForEach(Array(uncredited.enumerated()), id: \.offset) { _, session in
                        sessionRow(programId: programId, session: session, canEdit: canEditCredits)
                    }
                }
                .padding(ProgramsWeb.cardPad)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
            } else if date < model.today {
                Text("No sessions logged on this day.")
                    .font(Metric.font("sm"))
                    .foregroundStyle(Palette.textMuted)
            }
            if date >= model.today {
                planFreeDayCard(programId: programId)
            }
        }
    }

    private func occurrenceCard(
        programId: String,
        occurrence: JSONValue,
        index: Int,
        status: ProgramCalendarModel.Status?,
        manual: String?,
        dayRequirements: JSONValue?,
        sessionsById: [String: JSONValue],
        uncredited: [JSONValue],
        observed: Bool,
        canEditCredits: Bool
    ) -> some View {
        let dayId = occurrence["program_day_id"]?.string ?? ""
        let block = occurrence["block"].present ?? model.block(on: date)
        let blockColorHex = block?["color"]?.string
        let blockLabel: String? = block?["name"]?.string.map { name in
            if let wk = block?["week_index"]?.number { return "\(name) · Week \(Int(wk))" }
            return name
        }
        let req = occurrence["requirements"]
        let completedTemplateCount = req?["completed_template_ids"]?.array?.count ?? 0
        let occurrenceSessions: [JSONValue] = {
            var seen = Set<String>()
            var rows: [JSONValue] = []
            for credit in occurrence["credits"]?.array ?? [] {
                if let sid = credit["session_id"]?.string, seen.insert(sid).inserted, let s = sessionsById[sid] {
                    rows.append(s)
                }
            }
            return rows
        }()
        let hasTemplates = !(occurrence["templates"]?.array ?? []).isEmpty
        let dark = scheme == .dark

        return VStack(alignment: .leading, spacing: ProgramsWeb.sectionGap) {
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                if let blockLabel {
                    Text(blockLabel)
                        .font(Metric.font("2xs", weight: .medium))
                        .lineHeight(11, 11 * 1.55)
                        .foregroundStyle(blockColorHex.map { Color(hex: ThemeColors.adapt($0, dark: dark, minContrast: 4.5)) } ?? Palette.textMuted.color(dark: dark))
                }
                HStack(spacing: Metric.spacing("sm")) {
                    Text(occurrence["name"]?.string ?? "Program day")
                        .font(Metric.font("lg", weight: .bold))
                        .foregroundStyle(Palette.textPrimary)
                    if index == 0, let status {
                        // ProgramSidePane.module.css .dayStatusTrigger: 44pt on phones, tinted while open.
                        Button { showingStatusPopover.toggle() } label: {
                            ProgramStatusMark(status: status)
                                .frame(width: ProgramsWeb.touchTarget, height: ProgramsWeb.touchTarget)
                                .background(showingStatusPopover ? AnyShapeStyle(ColorMix("color-brand-primary", 10, "transparent")) : AnyShapeStyle(.clear),
                                            in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(BareButtonStyle())
                        // The web's trigger: "Change status for <day> on <date>: <status>".
                        .accessibilityLabel("Change status")
                        .accessibilityValue(manual.map { "Manual \($0)" } ?? "Automatic from completed sessions")
                        .fgDropdown(isPresented: $showingStatusPopover, width: ProgramsWeb.dropdownWidth) {
                            dayStatusMenu(manual: manual, occurrences: model.programDays(on: date).count)
                        }
                    }
                    Spacer()
                }
            }

            if req != nil {
                VStack(alignment: .leading, spacing: ProgramsWeb.toolbarGap) {
                    if let actCount = req?["item_count"]?.number, !(occurrence["activities"]?.array ?? []).isEmpty {
                        let doneCount = Int(req?["completed_item_count"]?.number ?? 0)
                        Text("\(doneCount) of \(Int(actCount)) sessions and activities completed.")
                            .font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                    } else {
                        Text("\(completedTemplateCount) of this definition’s templates completed.")
                            .font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                    }
                    if index == 0, let dayRequirements {
                        let done = Int(dayRequirements["completed_item_count"]?.number ?? Double(dayRequirements["completed_template_ids"]?.array?.count ?? 0))
                        let reqCount = Int(dayRequirements["required_item_count"]?.number ?? Double(dayRequirements["required_template_ids"]?.array?.count ?? 0))
                        let minNeeded = dayRequirements["completion_min_templates"]?.number.map(Int.init)
                        let suffix = minNeeded.map { "; \($0) needed to meet this day" } ?? ""
                        Text("\(done) completed; \(reqCount) required\(suffix).")
                            .font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                    }
                }
            }

            if observed && !occurrenceSessions.isEmpty {
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    ForEach(Array(occurrenceSessions.enumerated()), id: \.offset) { _, session in
                        sessionRow(programId: programId, session: session, canEdit: canEditCredits)
                    }
                }
                .padding(.top, Metric.spacing("2xs"))
            }

            if !uncredited.isEmpty {
                VStack(alignment: .leading, spacing: ProgramsWeb.toolbarGap) {
                    Text("Off-plan sessions").font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    Text("These don’t count toward this day unless you count them as a scheduled template.")
                        .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    ForEach(Array(uncredited.enumerated()), id: \.offset) { _, session in
                        sessionRow(programId: programId, session: session, canEdit: canEditCredits)
                    }
                }
                .padding(.top, Metric.spacing("xs"))
            }

            if hasTemplates {
                Button {
                    model.selectedDayId = dayId
                    model.showingDays = true
                    close()
                } label: {
                    Text(date < model.today ? "View plan" : "Edit plan")
                        .font(Metric.font("xs", weight: .medium))
                        .underline()
                        .foregroundStyle(Palette.textSecondary)
                }
                .buttonStyle(.plain)
                .padding(.top, Metric.spacing("2xs"))
            }

            if let defNote = occurrence["definition_note"]?.string, !defNote.isEmpty {
                Text("Schedule note: \(defNote)")
                    .font(Metric.font("xs"))
                    .foregroundStyle(Palette.textSecondary)
            }

            Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline)
                .padding(.top, Metric.spacing("2xs"))

            if moving == dayId {
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    DayField(title: "Move to date", value: $moveTo, timeZone: model.timeZone)
                    HStack(spacing: Metric.spacing("sm")) {
                        Button {
                            let target = moveTo
                            moving = nil
                            run { try await model.move(programId: programId, dayId: dayId, from: date, to: target); await reload() }
                        } label: {
                            Text("Move")
                                .font(Metric.font("xs", weight: .semibold)).foregroundStyle(.white)
                                .padding(.horizontal, Metric.spacing("md")).frame(minHeight: ProgramsWeb.actionButtonHeight)
                                .background(Palette.brand, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        }
                        .buttonStyle(.plain)
                        .disabled(moveTo.isEmpty || moveTo == date)
                        Button {
                            moving = nil
                        } label: {
                            Text("Cancel")
                                .font(Metric.font("xs", weight: .medium)).foregroundStyle(Palette.textPrimary)
                                .padding(.horizontal, Metric.spacing("md")).frame(minHeight: ProgramsWeb.actionButtonHeight)
                                .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if confirmingRemove == dayId {
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    Text("Remove only this occurrence on \(model.shortDate(date))? Other scheduled dates, saved plans, and logged sessions are kept.")
                        .font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                    HStack(spacing: Metric.spacing("sm")) {
                        Button {
                            confirmingRemove = nil
                            run { try await model.unschedule(programId: programId, dayId: dayId, on: date); await reload() }
                        } label: {
                            Text("Remove day")
                                .font(Metric.font("xs", weight: .semibold)).foregroundStyle(.white)
                                .padding(.horizontal, Metric.spacing("md")).frame(minHeight: ProgramsWeb.actionButtonHeight)
                                .background(Palette.danger, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        }
                        .buttonStyle(.plain)
                        Button {
                            confirmingRemove = nil
                        } label: {
                            Text("Cancel")
                                .font(Metric.font("xs", weight: .medium)).foregroundStyle(Palette.textPrimary)
                                .padding(.horizontal, Metric.spacing("md")).frame(minHeight: ProgramsWeb.actionButtonHeight)
                                .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                HStack(spacing: ProgramsWeb.actionGap) {
                    Button {
                        moving = dayId
                        moveTo = date
                    } label: {
                        Text("Move day")
                            .font(Metric.font("xs", weight: .medium))
                            .foregroundStyle(Palette.textPrimary)
                            .padding(.horizontal, ProgramsWeb.navPadding).frame(minHeight: ProgramsWeb.actionButtonHeight)
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                    }
                    .buttonStyle(.plain)

                    Button {
                        confirmingRemove = dayId
                    } label: {
                        Text("Remove from this date")
                            .font(Metric.font("xs", weight: .medium))
                            .foregroundStyle(Palette.danger)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(Metric.spacing("lg"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
    }

    /// ProgramDaySessionRow: template badge + completion check badge + credit menu, then Start / End / Duration.
    private func sessionRow(programId: String, session: JSONValue, canEdit: Bool) -> some View {
        let actions = ProgramCalendarModel.creditActions(session, canEdit: canEdit)
        let name = session["template"]?["name"]?.string ?? session["template_name"]?.string ?? session["name"]?.string ?? "Session"
        let completed = session["completed"]?.bool == true
        let paused = session["is_paused"]?.bool == true
        let start = formatClockTime(session["session_start"]?.string)
        let end = formatClockTime(session["session_end"]?.string ?? session["completed_at"]?.string)
        let duration = formatDurationHuman(session["total_duration_seconds"]?.number)

        return VStack(alignment: .leading, spacing: ProgramsWeb.toolbarGap) {
            HStack(spacing: Metric.spacing("sm")) {
                Button {
                    if let id = session["id"]?.string { swapPage { path.append(.session(rootId: model.rootId, sessionId: id)) } }
                } label: {
                    HStack(spacing: ProgramsWeb.toolbarGap) {
                        FeedTemplateBadge(name: name, color: SessionCardContent.templateColor(session))
                        if completed {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: ProgramsWeb.iconXl))
                                .foregroundStyle(Palette.success)
                        } else if paused {
                            Image(systemName: "pause.circle.fill")
                                .font(.system(size: ProgramsWeb.iconXl))
                                .foregroundStyle(Palette.warning)
                        } else {
                            Image(systemName: "clock.fill")
                                .font(.system(size: ProgramsWeb.iconLg))
                                .foregroundStyle(Palette.brand)
                        }
                    }
                }
                .buttonStyle(.plain)
                Spacer(minLength: 4)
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
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: ProgramsWeb.iconMd))
                            .foregroundStyle(Palette.textMuted)
                            .frame(width: ProgramsWeb.iconTargetW, height: ProgramsWeb.iconTargetSm)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Session credit")
                }
            }
            HStack(spacing: ProgramsWeb.sectionGap) {
                HStack(spacing: ProgramsWeb.cellGap) {
                    Text("Start").foregroundStyle(Palette.textMuted)
                    Text(start).fontWeight(.medium).foregroundStyle(Palette.textPrimary)
                }
                HStack(spacing: ProgramsWeb.cellGap) {
                    Text("End").foregroundStyle(Palette.textMuted)
                    Text(end).fontWeight(.medium).foregroundStyle(Palette.textPrimary)
                }
                if let duration {
                    Text(duration).foregroundStyle(Palette.textSecondary)
                }
            }
            .font(Metric.font("2xs"))
        }
    }

    private func planFreeDayCard(programId: String) -> some View {
        let definitions = model.syncedProgram(programId)?["days"]?.array ?? []
        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            Text("Plan this day").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
            Text("Schedule one of this program’s days here.")
                .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            ForEach(Array(definitions.enumerated()), id: \.offset) { _, day in
                if let dayId = day["id"]?.string {
                    Button {
                        run { try await model.schedule(programId: programId, dayId: dayId, on: date); await reload() }
                    } label: {
                        Text("Schedule \(day["name"]?.string ?? "program day")")
                            .font(Metric.font("xs", weight: .medium))
                            .foregroundStyle(Palette.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: ProgramsWeb.compactButtonHeight, alignment: .leading)
                            .padding(.horizontal, ProgramsWeb.navPadding)
                            .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(ProgramsWeb.cardPad)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
    }

    @ViewBuilder private func existingNotes(info: JSONValue?) -> some View {
        let notes = info?["notes"]?.array ?? []
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                ForEach(Array(notes.enumerated()), id: \.offset) { _, entry in
                    HStack(alignment: .top) {
                        Text(entry["content"]?.string ?? "")
                            .font(Metric.font("sm"))
                            .foregroundStyle(Palette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button {
                            if let id = entry["id"]?.string { run { try await model.deleteNote(id); await reload() } }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: ProgramsWeb.iconSm))
                                .foregroundStyle(Palette.textMuted)
                                .frame(width: ProgramsWeb.iconTargetSm, height: ProgramsWeb.iconTargetSm)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Delete note")
                    }
                    .padding(ProgramsWeb.navPadding)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
                    .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                }
            }
        }
    }

    private func noteComposerFooter(programId: String) -> some View {
        GoalNoteComposer(app: app, rootId: model.rootId, placeholder: "Add a note for \(model.shortDate(date))…") { content, attachments in
            try await model.addDateNote(programId: programId, date: date, content: content, attachments: attachments)
            await reload()
        }
        .padding(.horizontal, ProgramsWeb.cardPad).padding(.vertical, ProgramsWeb.navPadding)
        .background(ThemeColor("color-bg-surface"))
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline) }
    }

    /// Outside any program: just the completed sessions from the feed.
    @ViewBuilder private var completedFromFeed: some View {
        ForEach(Array(model.completedSessions(on: date).enumerated()), id: \.offset) { _, session in
            Button {
                if let id = session["id"]?.string { swapPage { path.append(.session(rootId: model.rootId, sessionId: id)) } }
            } label: {
                let name = session["template_name"]?.string ?? session["name"]?.string ?? "Session"
                HStack {
                    FeedTemplateBadge(name: name, color: SessionCardContent.templateColor(session))
                    Spacer(minLength: 0)
                }
                .padding(Metric.spacing("md"))
                .background(Palette.card, in: RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
                .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
            }
            .buttonStyle(.plain)
        }
    }
}

@MainActor
private func sidebarButton(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(title).font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.textPrimary)
            .frame(maxWidth: .infinity, minHeight: ProgramsWeb.sidebarButtonHeight)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
    }
    .buttonStyle(.plain)
}

/// ProgramMobileSidePane: Details (2×2 metrics grid, collapsible Blocks cards, + New block / + New event)
/// and Goals (indented goal hierarchy with connectors, level icons and deadlines), matching mobile web.
struct ProgramSidebarSheet: View {
    let model: ProgramCalendarModel
    @Binding var path: [Route]
    @Binding var tab: String
    let edit: (ProgramSheet) -> Void
    let run: (@escaping () async throws -> Void) -> Void
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @State private var showCompletedGoals = false
    /// Blocks folded the other way from their default (ProgramBlocksPanel.jsx: open unless completed or upcoming).
    @State private var flippedBlocks: Set<String> = []

    private var dark: Bool { scheme == .dark }

    private var headlineMetrics: (consistencyLabel: String, consistencyValue: String, goalsValue: String, streakValue: String, progressValue: String) {
        if let m = model.metrics {
            let mode = m["consistency"]?["mode"]?.string
            let cLabel = mode == "density" ? "ACTIVE-DAY DENSITY" : "CONSISTENCY"
            let cRate = m["consistency"]?["rate"]?.number
            let cVal = cRate.map { "\(Int(round($0 * 100)))%" } ?? "—"
            let gDone = Int(m["outcomes"]?["goals_completed_in_window"]?.number ?? 0)
            let gTotal = Int(m["outcomes"]?["goals_in_scope"]?.number ?? 0)
            let streak = Int(m["consistency"]?["current_streak"]?.number ?? 0)
            let pRate = m["program"]?["progress"]?["rate"]?.number
            let pVal = pRate.map { "\(Int(round($0 * 100)))%" } ?? "—"
            return (cLabel, cVal, "\(gDone) / \(gTotal)", "\(streak) \(streak == 1 ? "day" : "days")", pVal)
        }
        let statuses = model.weeks.flatMap { $0 }.map { model.status(on: $0.date) }
        let done = statuses.filter { $0 == .complete }.count
        let total = done + statuses.filter { $0 == .missed }.count
        let pct = total > 0 ? "\(Int(round(Double(done) / Double(total) * 100)))%" : "—"
        let allGoals = model.programGoalRows(includeCompleted: true)
        let doneGoals = allGoals.filter { $0.goal["completed"]?.bool == true }.count
        return ("CONSISTENCY", pct, "\(doneGoals) / \(allGoals.count)", "0 days", "—")
    }

    var body: some View {
        let program = model.displayProgram
        let programId = program?["id"]?.string
        VStack(spacing: ProgramsWeb.none) {
            HStack(spacing: ProgramsWeb.sectionGap) {
                FGToggleTabs(items: [("details", "Details"), ("goals", "Goals")], selection: $tab, size: .fill, minTabHeight: ProgramsWeb.touchTarget)
                Button("Collapse", action: close)
                    .buttonStyle(.fg(.secondary, size: .sm))
            }
            .padding(.horizontal, Metric.spacing("lg"))
            .padding(.top, ProgramsWeb.navPadding + Metric.spacing("sm"))
            .padding(.bottom, ProgramsWeb.navPadding)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline) }

            ScrollView {
                VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
                    if tab == "goals" {
                        goalsTab
                    } else {
                        detailsTab(programId: programId)
                    }
                }
                .padding(Metric.spacing("lg"))
            }

            if tab == "details", let programId {
                HStack(spacing: ProgramsWeb.sectionGap) {
                    Button { edit(.block(programId: programId, block: nil, start: nil, end: nil)) } label: {
                        Text("+ New block").font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: ProgramsWeb.collapseHeight)
                            .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: ProgramsWeb.hairline, dash: [4, 3])))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(BareButtonStyle())
                    .accessibilityLabel("New block")
                    Button { edit(.period(nil, dates: [])) } label: {
                        Text("+ New event").font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: ProgramsWeb.collapseHeight)
                            .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: ProgramsWeb.hairline, dash: [4, 3])))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(BareButtonStyle())
                    .accessibilityLabel("New event")
                }
                .padding(.horizontal, Metric.spacing("lg")).padding(.vertical, ProgramsWeb.navPadding)
                .background(Palette.card)
                .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline) }
            }
        }
    }

    @ViewBuilder private func detailsTab(programId: String?) -> some View {
        let m = headlineMetrics
        VStack(spacing: ProgramsWeb.none) {
            HStack(spacing: ProgramsWeb.none) {
                statCell(m.consistencyLabel, m.consistencyValue)
                Rectangle().fill(Palette.border).frame(width: ProgramsWeb.hairline)
                statCell("GOALS COMPLETED", m.goalsValue)
            }
            Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline)
            HStack(spacing: ProgramsWeb.none) {
                statCell("CURRENT STREAK", m.streakValue)
                Rectangle().fill(Palette.border).frame(width: ProgramsWeb.hairline)
                statCell("PROGRAM PROGRESS", m.progressValue)
            }
        }
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))

        let blocks = model.blocks.filter { programId == nil || $0["program_id"]?.string == programId }
            .sorted { ($0["start_date"]?.string ?? "") < ($1["start_date"]?.string ?? "") }
        VStack(alignment: .leading, spacing: ProgramsWeb.sectionGap) {
            Text("Blocks").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if blocks.isEmpty {
                Text("No blocks in this program yet.").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            }
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockCard(block, programId: programId ?? block["program_id"]?.string ?? "")
            }
            .padding(.top, Metric.spacing("xs"))
        }
    }

    private func statCell(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: ProgramsWeb.toolbarGap) {
            Text(label).font(Metric.font(size: ProgramsWeb.chipFontSize, weight: .semibold)).tracking(0.4).foregroundStyle(Palette.textMuted)
            Text(value).font(Metric.font(size: ProgramsWeb.statValueSize, weight: .bold)).foregroundStyle(Palette.textPrimary)
        }
        .padding(.vertical, ProgramsWeb.statPadV)
        .padding(.horizontal, Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func blockCard(_ block: JSONValue, programId: String) -> some View {
        let blockId = block["id"]?.string ?? ""
        let colorHex = block["color"]?.string ?? ProgramsWeb.defaultBlockHex
        let start = String((block["start_date"]?.string ?? "").prefix(10))
        let end = String((block["end_date"]?.string ?? "").prefix(10))
        let status: String = {
            if !end.isEmpty && end < model.today { return "Completed" }
            if !start.isEmpty && start > model.today { return "Upcoming" }
            return "Active"
        }()
        let expanded = (status == "Active") != flippedBlocks.contains(blockId)
        let weeksCount: Int = {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
            guard let s = f.date(from: start), let e = f.date(from: end) else { return 0 }
            let days = max(1, Calendar(identifier: .gregorian).dateComponents([.day], from: s, to: e).day.map { $0 + 1 } ?? 1)
            return max(1, Int(ceil(Double(days) / 7.0)))
        }()
        let subtitle = "\(model.shortDate(start)) – \(model.shortDate(end))\(weeksCount > 0 ? " · \(weeksCount) \(weeksCount == 1 ? "week" : "weeks")" : "")"
        let name = block["name"]?.string ?? "Block"
        let toggle = { if flippedBlocks.contains(blockId) { flippedBlocks.remove(blockId) } else { flippedBlocks.insert(blockId) } }
        return VStack(alignment: .leading, spacing: ProgramsWeb.sectionGap) {
            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                HStack(spacing: Metric.spacing("sm")) {
                    // The header folds the block on a tap; to VoiceOver its name is a heading and the chevron the
                    // control, as BlockHeader.jsx reads.
                    HStack(spacing: Metric.spacing("sm")) {
                        Text(name)
                            .font(Metric.font("md", weight: .semibold))
                            .foregroundStyle(Color(hex: colorHex))
                            .lineLimit(1)
                            .accessibilityAddTraits(.isHeader)
                        Text(status)
                            .font(Metric.font("2xs", weight: .medium))
                            .foregroundStyle(Palette.textSecondary)
                            .padding(.horizontal, Metric.spacing("sm")).padding(.vertical, Metric.spacing("2xs"))
                            .overlay(Capsule().strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: toggle)
                    HStack(spacing: Metric.spacing("xs")) {
                        Button(action: toggle) {
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: ProgramsWeb.iconMd, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                                .frame(width: ProgramsWeb.blockActionSide, height: ProgramsWeb.blockActionSide)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(BareButtonStyle())
                        .accessibilityLabel("\(expanded ? "Collapse" : "Expand") \(name)")
                        Button { edit(.block(programId: programId, block: block, start: nil, end: nil)) } label: {
                            Image(systemName: "square.and.pencil").font(.system(size: ProgramsWeb.iconLg)).foregroundStyle(Palette.textPrimary)
                                .frame(width: ProgramsWeb.blockActionSide, height: ProgramsWeb.blockActionSide)
                                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(BareButtonStyle())
                        .accessibilityLabel("Edit \(name)")
                        Button {
                            run { try await model.deleteBlock(programId: programId, blockId: blockId) }
                        } label: {
                            Image(systemName: "trash").font(.system(size: ProgramsWeb.iconLg)).foregroundStyle(Palette.textPrimary)
                                .frame(width: ProgramsWeb.blockActionSide, height: ProgramsWeb.blockActionSide)
                                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(BareButtonStyle())
                        .accessibilityLabel("Delete \(name)")
                    }
                }
                Text(subtitle).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            }
            if expanded {
                blockStatsView(blockId: blockId)
            }
        }
        .padding(.horizontal, Metric.spacing("md"))
        .padding(.vertical, expanded ? Metric.spacing("md") : Metric.spacing("sm"))
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
    }

    /// BlockHeaderStats: status counts row + Consistency, Goals completed/due, Longest streak.
    private func blockStatsView(blockId: String) -> some View {
        let blockMetric = (model.metrics?["blocks"]?.array ?? []).first {
            $0["block_id"]?.string == blockId || $0["id"]?.string == blockId
        }
        let counts = blockMetric?["status_counts"]
        let complete = Int(counts?["complete"]?.number ?? counts?["completed"]?.number ?? 0)
        let missed = Int(counts?["missed"]?.number ?? 0)
        let rest = Int(counts?["rest"]?.number ?? 0)
        let scheduled = Int(counts?["scheduled"]?.number ?? 0)
        let consistency = blockMetric?["consistency"]
        let observed = Int(consistency?["scheduled_days_observed"]?.number ?? 0)
        let met = Int(consistency?["met_days"]?.number ?? 0)
        let consistencyValue = (observed > 0 ? consistency?["rate"]?.number.map { "\(Int(round($0 * 100)))%" } : nil) ?? "—"
        let consistencyDetail = observed > 0 ? "\(met)/\(observed)" : ""
        let goalsDone = Int(blockMetric?["goals"]?["completed"]?.number ?? 0)
        let goalsDue = Int(blockMetric?["goals"]?["due"]?.number ?? 0)
        let streak = Int(blockMetric?["longest_streak"]?.number ?? blockMetric?["consistency"]?["longest_streak"]?.number ?? 0)
        let metricRows: [(String, String, String)] = [
            ("Consistency", consistencyValue, consistencyDetail),
            ("Goals completed/due", "\(goalsDone)/\(goalsDue)", ""),
            ("Longest streak", "\(streak) \(streak == 1 ? "day" : "days")", ""),
        ]
        return VStack(alignment: .leading, spacing: ProgramsWeb.sectionGap) {
            HStack(spacing: Metric.spacing("sm")) {
                statusCountItem(.complete, count: complete)
                statusCountItem(.missed, count: missed)
                statusCountItem(.rest, count: rest)
                statusCountItem(.scheduled, count: scheduled)
            }
            VStack(spacing: Metric.spacing("sm")) {
                ForEach(Array(metricRows.enumerated()), id: \.offset) { idx, row in
                    if idx > 0 { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline) }
                    HStack(alignment: .firstTextBaseline, spacing: Metric.spacing("md")) {
                        FGText(row.0, size: .xxs, tone: .secondary, weight: .semibold)
                        Spacer(minLength: 0)
                        HStack(alignment: .firstTextBaseline, spacing: ProgramsWeb.toolbarGap) {
                            FGText(row.1, size: .base, tone: .primary, weight: .bold).monospacedDigit()
                            if !row.2.isEmpty {
                                FGText(row.2, size: .xxs, tone: .muted).monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
        .padding(.vertical, Metric.spacing("xs"))
    }

    private func statusCountItem(_ status: ProgramCalendarModel.Status, count: Int) -> some View {
        HStack(spacing: Metric.spacing("xs")) {
            ProgramStatusMark(status: status)
            FGText("\(count)", size: .xs, tone: .secondary, weight: .semibold).monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var goalsTab: some View {
        let levels = app.goalLevels(rootId: model.rootId)
        let rows = model.programGoalRows(includeCompleted: showCompletedGoals)
        if rows.isEmpty {
            Text("No goals associated")
                .font(Metric.font("sm")).italic().foregroundStyle(Palette.textMuted)
                .padding(.top, Metric.spacing("xs"))
        } else {
            HStack {
                Text("Select a goal's icon to add a goal under it.")
                    .font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
                Spacer(minLength: Metric.spacing("sm"))
                Toggle("Show completed", isOn: $showCompletedGoals)
                    .toggleStyle(CheckboxStyle())
                    .font(Metric.font("2xs"))
                    .fixedSize()
            }
            let hierarchyRows = FGGoalHierarchy<EmptyView>.rows(from: rows.map { (goal: $0.goal, depth: $0.depth) })
            FGGoalHierarchy(
                rows: hierarchyRows,
                levels: levels,
                variant: .plan,
                open: { id in
                    close()
                    path.append(.goal(rootId: model.rootId, goalId: id))
                },
                onGoalIconClick: { id in
                    close()
                    path.append(.goal(rootId: model.rootId, goalId: id))
                },
                getGoalIconActionLabel: { goal in
                    "Add goal under \(goal["name"]?.string ?? "goal")"
                },
                getGoalMetaLabel: { goal in
                    if let due = GoalTiming.due(deadline: goal["deadline"]?.string, today: model.today) {
                        return "Due: \(due.label)"
                    }
                    return "No deadline"
                }
            )
        }
    }
}

/// ProgramDaysView: the chosen program day, its empty states, and its dates with their status.
struct ProgramDaysMain: View {
    let model: ProgramCalendarModel
    @Binding var path: [Route]
    var editDay: (JSONValue?) -> Void = { _ in }
    @State private var planDate: String?
    @State private var compareDate: String?

    var body: some View {
        ScrollView {
            VStack(spacing: Metric.spacing("lg")) {
                if let day = model.selectedDay {
                    Text(day["name"]?.string ?? "Program day").font(Metric.font(size: ProgramsWeb.titleFontSize, weight: .semibold))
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
            .padding(Metric.spacing("lg"))
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .gridPaper()
        .clipped()
    }

    private func empty(_ title: String, _ detail: String, _ action: String, perform: @escaping () -> Void) -> some View {
        VStack(spacing: ProgramsWeb.sectionGap) {
            Text(title).font(Metric.font("xl", weight: .semibold)).foregroundStyle(Palette.textPrimary)
            Text(detail).font(Metric.font("base")).foregroundStyle(Palette.textSecondary).multilineTextAlignment(.center)
            Button(action: perform) {
                Text(action).font(Metric.font("base", weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, ProgramsWeb.emptyButtonPadH).frame(minHeight: ProgramsWeb.bulkButtonHeight)
                    .background(Palette.brand, in: RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
            }
            .buttonStyle(.plain)
        }
        .padding(.top, Metric.spacing("sm"))
    }

    @Environment(\.colorScheme) private var scheme

    /// PlanBucketRows + PlanOccurrenceStrip, then the chosen date's plans (the next date first, as pickDefaultDate does).
    private func plan(_ day: JSONValue, dates: [String]) -> some View {
        let chosen = planDate.flatMap { dates.contains($0) ? $0 : nil } ?? dates.first { $0 >= model.today } ?? dates.last ?? ""
        let chosenIndex = dates.firstIndex(of: chosen)
        let buckets = model.dayBuckets(dates: dates)
        let activeBlock = buckets.blocks.first { $0.start <= chosen && chosen <= $0.end }
        let activeOutside = activeBlock == nil && buckets.outside.contains(chosen)
        let dark = scheme == .dark

        return VStack(alignment: .leading, spacing: ProgramsWeb.sectionGap) {
            if !buckets.blocks.isEmpty {
                VStack(spacing: ProgramsWeb.none) {
                    HStack(spacing: ProgramsWeb.none) {
                        ForEach(Array(buckets.blocks.enumerated()), id: \.element.id) { idx, block in
                            let selected = activeBlock?.id == block.id
                            let empty = block.dates.isEmpty
                            let blockHex = block.color ?? ProgramsWeb.defaultBlockHex
                            let labelColor = Color(hex: ThemeColors.adapt(blockHex, dark: dark, minContrast: 4.5))
                            if idx > 0 { Rectangle().fill(Palette.border).frame(width: ProgramsWeb.hairline) }
                            Button {
                                if let first = block.dates.first { planDate = first }
                            } label: {
                                Text(block.name)
                                    .font(Metric.font("xs", weight: selected ? .semibold : .medium))
                                    .foregroundStyle(empty ? AnyShapeStyle(Palette.textMuted) : AnyShapeStyle(labelColor))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(maxWidth: .infinity, minHeight: ProgramsWeb.compactButtonHeight)
                                    .padding(.horizontal, ProgramsWeb.toolbarGap)
                                    .background(selected ? AnyShapeStyle(ColorMix(.hex(blockHex), 16, "color-bg-card")) : AnyShapeStyle(Palette.card))
                                    .opacity(empty ? ProgramsWeb.emptyBucketOpacity : 1)
                            }
                            .buttonStyle(.plain)
                            .disabled(empty)
                        }
                        if !buckets.outside.isEmpty {
                            Rectangle().fill(Palette.border).frame(width: ProgramsWeb.hairline)
                            Button {
                                if let first = buckets.outside.first { planDate = first }
                            } label: {
                                Text("Outside blocks")
                                    .font(Metric.font("xs", weight: activeOutside ? .semibold : .medium))
                                    .foregroundStyle(Palette.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .padding(.horizontal, ProgramsWeb.navPadding)
                                    .frame(minHeight: ProgramsWeb.compactButtonHeight)
                                    .background(activeOutside ? AnyShapeStyle(ColorMix("color-brand-primary", 18, "color-bg-card")) : AnyShapeStyle(Palette.card))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(height: ProgramsWeb.compactButtonHeight)
                    if let activeBlock, !activeBlock.weeks.isEmpty {
                        let blockHex = activeBlock.color ?? ProgramsWeb.defaultBlockHex
                        Rectangle().fill(Color(hex: ThemeColors.adapt(blockHex, dark: dark)).opacity(ProgramsWeb.subtleBorderOpacity)).frame(height: ProgramsWeb.hairline)
                        HStack(spacing: ProgramsWeb.none) {
                            ForEach(Array(activeBlock.weeks.enumerated()), id: \.element.id) { wIdx, week in
                                let weekSelected = week.start <= chosen && chosen <= week.end
                                let empty = week.dates.isEmpty
                                if wIdx > 0 { Rectangle().fill(Palette.border).frame(width: ProgramsWeb.hairline) }
                                Button {
                                    if let first = week.dates.first { planDate = first }
                                } label: {
                                    Text("W\(week.index)")
                                        .font(Metric.font("2xs", weight: weekSelected ? .semibold : .regular))
                                        .foregroundStyle(empty ? Palette.textMuted : Palette.textPrimary)
                                        .frame(maxWidth: .infinity, minHeight: ProgramsWeb.weekStripHeight)
                                        .background(weekSelected ? AnyShapeStyle(ColorMix(.hex(blockHex), 16, "color-bg-card")) : AnyShapeStyle(Palette.cardAlt))
                                        .opacity(empty ? ProgramsWeb.disabledOpacity : 1)
                                }
                                .buttonStyle(.plain)
                                .disabled(empty)
                            }
                        }
                        .frame(height: ProgramsWeb.weekStripHeight)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
                .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
            }

            HStack(spacing: ProgramsWeb.toolbarGap) {
                Button {
                    if let idx = chosenIndex, idx > 0 { planDate = dates[idx - 1] }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: ProgramsWeb.iconSm, weight: .semibold))
                        .foregroundStyle((chosenIndex ?? 0) > 0 ? Palette.textPrimary : Palette.textMuted)
                        .frame(width: ProgramsWeb.iconTargetSm, height: ProgramsWeb.compactButtonHeight)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
                        .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                }
                .buttonStyle(.plain)
                .disabled((chosenIndex ?? 0) <= 0)
                .accessibilityLabel("Previous date")

                ScrollViewReader { reader in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: ProgramsWeb.toolbarGap) {
                            ForEach(dates, id: \.self) { date in
                                let selected = date == chosen
                                Button { planDate = date } label: {
                                    HStack(spacing: ProgramsWeb.dateChipGap) {
                                        Text(date == model.today ? "Today" : model.shortDate(date))
                                            .font(Metric.font("xs", weight: selected ? .semibold : .regular))
                                            .foregroundStyle(Palette.textPrimary)
                                        if let status = model.status(on: date) {
                                            ProgramStatusMark(status: status, size: .sm)
                                        }
                                    }
                                    .padding(.horizontal, ProgramsWeb.navPadding)
                                    .frame(minHeight: ProgramsWeb.compactButtonHeight)
                                    .background(selected ? AnyShapeStyle(ColorMix("color-brand-primary", 14, "color-bg-card")) : AnyShapeStyle(Palette.card),
                                                in: RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
                                    .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(selected ? Palette.brand : Palette.border, lineWidth: selected ? 1.5 : ProgramsWeb.hairline))
                                }
                                .buttonStyle(.plain)
                                .id(date)
                                .accessibilityLabel("\(model.longDate(date))\(date == model.today ? ", today" : "")")
                                .accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }
                    }
                    .onAppear { reader.scrollTo(chosen, anchor: .center) }
                    .onChange(of: chosen) { _, next in
                        withAnimation { reader.scrollTo(next, anchor: .center) }
                    }
                }

                Button {
                    if let idx = chosenIndex, idx < dates.count - 1 { planDate = dates[idx + 1] }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: ProgramsWeb.iconSm, weight: .semibold))
                        .foregroundStyle((chosenIndex ?? dates.count) < dates.count - 1 ? Palette.textPrimary : Palette.textMuted)
                        .frame(width: ProgramsWeb.iconTargetSm, height: ProgramsWeb.compactButtonHeight)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
                        .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                }
                .buttonStyle(.plain)
                .disabled((chosenIndex ?? dates.count) >= dates.count - 1)
                .accessibilityLabel("Next date")
            }

            if let programId = model.displayProgram?["id"]?.string, let dayId = day["id"]?.string, !chosen.isEmpty {
                if model.compareDays, dates.count > 1 {
                    let defaultCompare = dates.last { $0 < chosen } ?? dates.first { $0 != chosen } ?? chosen
                    let cmp = compareDate.flatMap { dates.contains($0) && $0 != chosen ? $0 : nil } ?? defaultCompare
                    VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                        HStack {
                            FGText("Comparing with", size: .xs, tone: .muted, weight: .semibold)
                            Spacer(minLength: 0)
                            Menu {
                                ForEach(dates.filter { $0 != chosen }, id: \.self) { candidate in
                                    Button(model.longDate(candidate)) { compareDate = candidate }
                                }
                            } label: {
                                HStack(spacing: Metric.spacing("xs")) {
                                    FGText(model.longDate(cmp), size: .xs, tone: .brand, weight: .semibold)
                                    Image(systemName: "chevron.down").font(.system(size: ProgramsWeb.tinyFontSize, weight: .semibold)).foregroundStyle(Palette.brand)
                                }
                                .padding(.horizontal, Metric.spacing("sm")).padding(.vertical, Metric.spacing("xs"))
                                .background(Palette.card, in: RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
                                .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                            }
                        }
                        ProgramDayPlans(model: model, programId: programId, dayId: dayId, date: cmp, availableDates: dates)
                    }
                }
                ProgramDayPlans(model: model, programId: programId, dayId: dayId, date: chosen, availableDates: dates)
            }
        }
    }
}

/// ProgramDaysNavigator: Details | Goals tabs + Collapse, Compare two days switch, and every program day
/// with its schedule, status counts + consistency, colored session template badges, reorder/edit actions, and + New program day.
struct ProgramDaysNavigator: View {
    let model: ProgramCalendarModel
    @Binding var path: [Route]
    @Binding var tab: String
    let edit: (ProgramSheet) -> Void
    let run: (@escaping () async throws -> Void) -> Void
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @State private var showCompletedGoals = false

    private func templateColor(for template: JSONValue) -> String {
        if let id = template["id"]?.string,
           let full = model.templates.first(where: { $0["id"]?.string == id }) {
            let color = SessionCardContent.templateColor(full)
            if color != SessionTime.defaultTemplateColor { return color }
        }
        return SessionCardContent.templateColor(template)
    }

    var body: some View {
        VStack(spacing: ProgramsWeb.none) {
            HStack(spacing: ProgramsWeb.sectionGap) {
                FGToggleTabs(items: [("details", "Details"), ("goals", "Goals")], selection: $tab, size: .fill, minTabHeight: ProgramsWeb.touchTarget)
                Button("Collapse", action: close)
                    .buttonStyle(.fg(.secondary, size: .sm))
            }
            .padding(.horizontal, Metric.spacing("lg"))
            .padding(.top, ProgramsWeb.navPadding + Metric.spacing("sm"))
            .padding(.bottom, ProgramsWeb.navPadding)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline) }

            ScrollView {
                VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                    if tab == "goals" {
                        goalsTab
                    } else {
                        daysTab
                    }
                }
                .padding(Metric.spacing("lg"))
            }

            if tab == "details", let programId = model.displayProgram?["id"]?.string {
                Button {
                    close()
                    edit(.day(programId: programId, day: nil))
                } label: {
                    Text("+ New program day").font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: ProgramsWeb.bulkButtonHeight)
                        .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: ProgramsWeb.hairline, dash: [4, 3])))
                        .contentShape(Rectangle())
                }
                .buttonStyle(BareButtonStyle())
                .accessibilityLabel("New program day")
                .padding(.horizontal, Metric.spacing("lg")).padding(.vertical, ProgramsWeb.navPadding)
                .background(Palette.card)
                .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline) }
            }
        }
    }

    @ViewBuilder private var daysTab: some View {
        let days = model.programDayDefinitions
        if days.isEmpty {
            FGText("Program days hold the sessions you plan. Give one weekdays and it repeats across the whole program.", size: .sm, tone: .muted)
        } else {
            // Compare two days toggle row (ProgramDaysNavigator.jsx .compareToggle).
            // FGSwitchStyle draws only the switch control, so the row renders the label beside it.
            HStack {
                FGText("Compare two days", size: .sm, tone: .primary, weight: .medium)
                Spacer(minLength: 0)
                Toggle("Compare two days", isOn: Binding(get: { model.compareDays }, set: { model.compareDays = $0 }))
                    .toggleStyle(.fgSwitch)
            }
            .padding(.horizontal, Metric.spacing("md"))
            .padding(.vertical, ProgramsWeb.navPadding)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
            .contentShape(Rectangle())
            .onTapGesture { model.compareDays.toggle() }

            let selected = model.selectedDay?["id"]?.string
            let programId = model.displayProgram?["id"]?.string
            VStack(spacing: Metric.spacing("sm")) {
                ForEach(Array(days.enumerated()), id: \.offset) { idx, day in
                    let dayId = day["id"]?.string ?? "\(idx)"
                    let isSelected = dayId == selected
                    let name = day["name"]?.string ?? "Program day"
                    let dates = model.dates(of: day)
                    let counts = Dictionary(grouping: dates.compactMap(model.status(on:)), by: { $0 }).mapValues(\.count)
                    let done = counts[.complete] ?? 0
                    let missed = counts[.missed] ?? 0
                    let observed = done + missed
                    let pctText = observed > 0 ? "\(Int(round(Double(done) / Double(observed) * 100)))%" : "—"
                    let templates = day["templates"]?.array ?? []

                    VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                        HStack(alignment: .top, spacing: Metric.spacing("xs")) {
                            Button {
                                model.selectedDayId = day["id"]?.string
                                close()
                            } label: {
                                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                                    FGText(name, size: .base, weight: .semibold)
                                    FGText(model.dayScheduleSummary(day, dates: dates), size: .xs, tone: .muted)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(BareButtonStyle())
                            .accessibilityAddTraits(isSelected ? .isSelected : [])

                            if let programId {
                                HStack(spacing: ProgramsWeb.none) {
                                    if days.count > 1 {
                                        Button {
                                            reorder(days: days, programId: programId, from: idx, to: idx - 1)
                                        } label: {
                                            Image(systemName: "chevron.up")
                                                .font(.system(size: ProgramsWeb.iconMd, weight: .semibold))
                                                .foregroundStyle(Palette.textSecondary)
                                                .opacity(idx > 0 ? 1 : ProgramsWeb.disabledOpacity)
                                                .frame(width: ProgramsWeb.iconTargetSm, height: ProgramsWeb.iconTargetSm)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(BareButtonStyle())
                                        .disabled(idx == 0)
                                        .accessibilityLabel("Move \(name) up")

                                        Button {
                                            reorder(days: days, programId: programId, from: idx, to: idx + 1)
                                        } label: {
                                            Image(systemName: "chevron.down")
                                                .font(.system(size: ProgramsWeb.iconMd, weight: .semibold))
                                                .foregroundStyle(Palette.textSecondary)
                                                .opacity(idx < days.count - 1 ? 1 : ProgramsWeb.disabledOpacity)
                                                .frame(width: ProgramsWeb.iconTargetSm, height: ProgramsWeb.iconTargetSm)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(BareButtonStyle())
                                        .disabled(idx == days.count - 1)
                                        .accessibilityLabel("Move \(name) down")
                                    }
                                    Button {
                                        close()
                                        edit(.day(programId: programId, day: day))
                                    } label: {
                                        Image(systemName: "square.and.pencil")
                                            .font(.system(size: ProgramsWeb.iconLg))
                                            .foregroundStyle(Palette.textSecondary)
                                            .frame(width: ProgramsWeb.iconTargetSm, height: ProgramsWeb.iconTargetSm)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(BareButtonStyle())
                                    .accessibilityLabel("Edit \(name)")
                                }
                            }
                        }

                        if !dates.isEmpty {
                            HStack(spacing: ProgramsWeb.sectionGap) {
                                HStack(spacing: ProgramsWeb.sectionGap) {
                                    ForEach([ProgramCalendarModel.Status.complete, .missed, .rest, .scheduled], id: \.self) { status in
                                        HStack(spacing: ProgramsWeb.cellGap) {
                                            ProgramStatusMark(status: status, size: .sm)
                                            FGText("\(counts[status] ?? 0)", size: .xs, tone: .secondary, weight: .semibold).monospacedDigit()
                                        }
                                    }
                                }
                                Spacer(minLength: 0)
                                HStack(alignment: .firstTextBaseline, spacing: Metric.spacing("xs")) {
                                    FGText(pctText, size: .sm, tone: .primary, weight: .bold).monospacedDigit()
                                    if observed > 0 {
                                        FGText("\(done)/\(observed)", size: .xxs, tone: .muted).monospacedDigit()
                                    }
                                }
                            }
                        }

                        if !templates.isEmpty {
                            FlowLayout(spacing: Metric.spacing("xs"), lineSpacing: Metric.spacing("xs")) {
                                ForEach(Array(templates.enumerated()), id: \.offset) { _, template in
                                    let tName = template["name"]?.string ?? "Template"
                                    Button {
                                        model.selectedDayId = day["id"]?.string
                                        close()
                                    } label: {
                                        FeedTemplateBadge(name: tName, color: templateColor(for: template))
                                    }
                                    .buttonStyle(BareButtonStyle())
                                    .accessibilityLabel("Plan \(tName) for \(name)")
                                }
                            }
                        } else {
                            FGText("Add a session template to plan this day.", size: .xs, tone: .muted)
                        }
                    }
                    .padding(Metric.spacing("md"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(isSelected ? AnyShapeStyle(ColorMix("color-brand-primary", 10, "color-bg-card")) : AnyShapeStyle(.clear),
                                in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.brand, lineWidth: ProgramsWeb.hairline)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        model.selectedDayId = day["id"]?.string
                        close()
                    }
                }
            }
        }
    }

    private func reorder(days: [JSONValue], programId: String, from: Int, to: Int) {
        guard days.indices.contains(from), days.indices.contains(to) else { return }
        run {
            var ids = days.compactMap { $0["id"]?.string }
            guard ids.indices.contains(from), ids.indices.contains(to) else { return }
            ids.swapAt(from, to)
            _ = try await OnlineAction.send(app, "PUT", "\(model.rootId)/programs/\(programId)/days/reorder",
                                            body: ["day_ids": .array(ids.map(JSONValue.string))])
            await app.syncNow()
        }
    }

    @ViewBuilder private var goalsTab: some View {
        let levels = app.goalLevels(rootId: model.rootId)
        let rows = model.programGoalRows(includeCompleted: showCompletedGoals)
        if rows.isEmpty {
            Text("No goals associated")
                .font(Metric.font("sm")).italic().foregroundStyle(Palette.textMuted)
                .padding(.top, Metric.spacing("xs"))
        } else {
            HStack {
                Text("Select a goal's icon to add a goal under it.")
                    .font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
                Spacer(minLength: Metric.spacing("sm"))
                Toggle("Show completed", isOn: $showCompletedGoals)
                    .toggleStyle(CheckboxStyle())
                    .font(Metric.font("2xs"))
                    .fixedSize()
            }
            let hierarchyRows = FGGoalHierarchy<EmptyView>.rows(from: rows.map { (goal: $0.goal, depth: $0.depth) })
            FGGoalHierarchy(
                rows: hierarchyRows,
                levels: levels,
                variant: .plan,
                open: { id in
                    close()
                    path.append(.goal(rootId: model.rootId, goalId: id))
                },
                onGoalIconClick: { id in
                    close()
                    path.append(.goal(rootId: model.rootId, goalId: id))
                },
                getGoalIconActionLabel: { goal in
                    "Add goal under \(goal["name"]?.string ?? "goal")"
                },
                getGoalMetaLabel: { goal in
                    if let due = GoalTiming.due(deadline: goal["deadline"]?.string, today: model.today) {
                        return "Due: \(due.label)"
                    }
                    return "No deadline"
                }
            )
        }
    }
}
