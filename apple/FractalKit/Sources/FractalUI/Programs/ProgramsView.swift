import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// ProgramCalendarPage.module.css and ProgramCalendarView.module.css one-off sizes.
enum ProgramsWeb {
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
    static let daysMainPadH: CGFloat = 24 // web: client/src/pages/ProgramCalendarPage.module.css .daysModePanel
    static let toolbarPadH: CGFloat = 13 // web: client/src/components/programs/ProgramCalendarView.module.css .calendarContainer (--spacing-md + 1px border)
    static let toolbarPadTop: CGFloat = 18 // web: client/src/components/programs/ProgramCalendarView.module.css .toolbar
    static let toolbarTitleGap: CGFloat = 2 // web: client/src/components/programs/ProgramCalendarView.module.css .toolbar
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
    static let dayNamePadY: CGFloat = 6 // web: client/src/components/programs/days/ProgramDaysNavigator.module.css .dayName
    static let statPad: CGFloat = 12 // web: client/src/components/programs/ProgramOverview.module.css .stats > div
    static let statGap: CGFloat = 5 // web: client/src/components/programs/ProgramOverview.module.css .stats dd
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
    static let selectedBorderWidth: CGFloat = 1.5 // web: client/src/components/programs/days/ProgramDaysView.module.css .dateChip
    static let checkboxScale: CGFloat = 0.8 // web: client/src/components/programs/ProgramCalendarView.module.css .toolbar
    static let dayTitleMinScale: CGFloat = 0.88 // web: client/src/components/programs/ProgramSidePane.module.css .title
    static let minContrast: Double = 4.5 // web: client/src/components/programs/ProgramSidePane.module.css .blockLabel
    static let dropdownLineHeightSm: CGFloat = 13 // web: client/src/components/programs/ProgramSidePane.module.css .dayStatusDropdown
    static let dropdownLineHeightXs: CGFloat = 12 // web: client/src/components/programs/ProgramSidePane.module.css .dayStatusDropdown
    static let blockLabelLineHeight: CGFloat = 11 // web: client/src/components/programs/ProgramSidePane.module.css .blockLabel
    static let lineHeightLoose: CGFloat = 1.55 // web: client/src/components/programs/ProgramSidePane.module.css .dayStatusDropdown
    static let lineHeightSnug: CGFloat = 1.4 // web: client/src/components/programs/ProgramSidePane.module.css .dayStatusDropdown
    static let bodyTopPadExtra: CGFloat = 2 // web: client/src/components/programs/ProgramSidePane.module.css .body
    static let statusPadExtra: CGFloat = 1 // web: client/src/components/programs/ProgramSidePane.module.css .dayStatusDropdown
    static let dashedBorder: [CGFloat] = [4, 3] // web: client/src/components/programs/days/ProgramDaysNavigator.module.css .addDayButton
    static let statLabelTracking: CGFloat = 0.4 // web: client/src/components/programs/ProgramOverview.module.css .stats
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
                        ProgramPageTitle(model: model) { sheet = .options }
                        if model.showingDays {
                            ProgramDaysView(model: model, path: $path) { day in
                                if let id = model.displayProgram?["id"]?.string { sheet = .day(programId: id, day: day) }
                            }
                        } else {
                        ProgramCalendarToolbar(model: model)
                            .padding(.horizontal, ProgramsWeb.toolbarPadH)
                            .padding(.top, ProgramsWeb.toolbarPadTop)
                            .background(Palette.card)
                            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.borderRule) }
                        ScrollViewReader { reader in
                        ScrollView {
                            VStack(spacing: Metric.spacing("md")) {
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
                            ProgramDayPane(model: model, date: date, path: $path, run: run) { model.selectedDate = nil }
                        } else if sidebar && model.showingDays {
                            ProgramDaysNavigator(model: model, path: $path, tab: $sidebarTab, edit: { sheet = $0 }, run: run) { sidebar = false }
                        } else if sidebar {
                            ProgramSidebarSheet(model: model, path: $path, tab: $sidebarTab, edit: { sheet = $0 }, run: run) { sidebar = false }
                        }
                    }
                }
                if model.selecting && !model.selectedDates.isEmpty {
                    ProgramDayStatusBulkBar(
                        model: model,
                        run: run,
                        onAddBlock: { id, start, end in sheet = .block(programId: id, block: nil, start: start, end: end) },
                        onPlanEvent: { dates in sheet = .period(nil, dates: dates) }
                    )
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
        return Button { if model.selecting { model.toggle(day.date); Haptics.tick() } else { model.selectedDate = day.date } } label: {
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
    /// Blocks folded the other way from their default (ProgramBlocksPanel.jsx: open unless completed or upcoming).
    @State private var flippedBlocks: Set<String> = []

    private var dark: Bool { scheme == .dark }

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
        let blocks = model.blocks.filter { programId == nil || $0["program_id"]?.string == programId }
            .sorted { ($0["start_date"]?.string ?? "") < ($1["start_date"]?.string ?? "") }
        ProgramOverview(model: model, onEditPeriod: { edit(.period($0, dates: [])) }) {
            VStack(alignment: .leading, spacing: ProgramsWeb.sectionGap) {
                FGText("Blocks", size: .md, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                if blocks.isEmpty {
                    FGText("No blocks in this program yet.", size: .sm, tone: .muted)
                }
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    blockCard(block, programId: programId ?? block["program_id"]?.string ?? "")
                }
                .padding(.top, Metric.spacing("xs"))
            }
        }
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
        let (weeksCount, currentWeekIndex): (Int, Int?) = {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
            guard let s = f.date(from: start), let e = f.date(from: end) else { return (0, nil) }
            let cal = Calendar(identifier: .gregorian)
            let days = max(1, cal.dateComponents([.day], from: s, to: e).day.map { $0 + 1 } ?? 1)
            let total = max(1, Int(ceil(Double(days) / 7.0)))
            guard status == "Active", let t = f.date(from: model.today) else { return (total, nil) }
            let elapsed = max(0, cal.dateComponents([.day], from: s, to: t).day ?? 0)
            return (total, min(total, elapsed / 7 + 1))
        }()
        let weekText = weeksCount > 0
            ? (currentWeekIndex.map { " · Week \($0) of \(weeksCount)" } ?? " · \(weeksCount) \(weeksCount == 1 ? "week" : "weeks")")
            : ""
        let subtitle = "\(model.shortDate(start)) – \(model.shortDate(end))\(weekText)"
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
                        ProgramStatusBadge(status: status)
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
                            run { try await model.deleteBlock(programId: programId, blockId: blockId); Haptics.destructive() }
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
                let blockMetric = (model.metrics?["blocks"]?.array ?? []).first {
                    $0["block_id"]?.string == blockId || $0["id"]?.string == blockId
                }
                BlockHeaderStats(blockMetric: blockMetric)
            }
        }
        .padding(.horizontal, Metric.spacing("md"))
        .padding(.vertical, expanded ? Metric.spacing("md") : Metric.spacing("sm"))
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
    }

    @ViewBuilder private var goalsTab: some View {
        ProgramSidebar(model: model, path: $path, close: close)
    }
}

