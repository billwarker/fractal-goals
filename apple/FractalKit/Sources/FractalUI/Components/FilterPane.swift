import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// components/layout/ResponsiveSidePane.jsx at phone width: a bottom sheet over a dimmed page, closed by
/// the backdrop, a drag down on its handle (SheetHandle.jsx: a quarter of the way, or a flick), or its
/// own button.
struct BottomSheet<Content: View>: View {
    @Binding var isPresented: Bool
    /// The sheet's height when the caller knows the whole screen's (the container is less of it).
    var height: CGFloat?
    @ViewBuilder let content: Content
    @State private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { box in
            // --mobile-sidebar-height: min(82dvh, 760px, the viewport less the navigation).
            let height = self.height ?? min(box.size.height * 0.82, 760, box.size.height - 56)
            ZStack(alignment: .bottom) {
                if isPresented {
                    // ResponsiveSidePane.module.css .backdrop: half black (a lighter dim than a modal's).
                    Color.black.opacity(0.5)
                        .ignoresSafeArea()
                        .onTapGesture { close() }
                        .transition(.opacity)
                        .accessibilityHidden(true)
                    VStack(spacing: 0) {
                        FGSheetHandle()
                            .padding(.top, 10)
                            .frame(maxWidth: .infinity, minHeight: 15, alignment: .top)
                            // The strip above the header takes the drag, as the handle's ::before does.
                            .contentShape(Rectangle().inset(by: -12))
                            .gesture(DragGesture()
                                .onChanged { drag = max(0, $0.translation.height) }
                                .onEnded { value in
                                    let flick = value.predictedEndTranslation.height - value.translation.height > 120
                                    if value.translation.height >= height * 0.25 || (flick && value.translation.height >= 24) {
                                        close()
                                    } else {
                                        withAnimation(.spring(duration: 0.2)) { drag = 0 }
                                    }
                                })
                            .accessibilityHidden(true)
                        content.frame(maxHeight: .infinity, alignment: .top)
                            // ResponsiveSidePane's sheet: `padding-bottom: env(safe-area-inset-bottom)`. The panel
                            // runs under the home indicator; its contents (a docked note bar) stop above it.
                            .padding(.bottom, box.safeAreaInsets.bottom)
                    }
                    .frame(height: height + box.safeAreaInsets.bottom, alignment: .top)
                    .frame(maxWidth: .infinity)
                    // The web's ResponsiveSidePane sheet, as measured (FGSheetPanel draws the same).
                    .background(ComponentSpecs.responsiveSidePane.root.background)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: ComponentSpecs.responsiveSidePane.root.radius,
                                                      topTrailingRadius: ComponentSpecs.responsiveSidePane.root.radius))
                    .specShadow(ComponentSpecs.responsiveSidePane.root.shadow)
                    .paritySurface("sheet")
                    .offset(y: drag)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                    .accessibilityAddTraits(.isModal)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .ignoresSafeArea(edges: .bottom)
        }
        .animation(.spring(duration: 0.28), value: isPresented)
        .onChange(of: isPresented) { was, now in
            if !was && now { Haptics.softOpen() }
        }
    }

    private func close() {
        isPresented = false
        drag = 0
    }
}

/// components/common/SidePaneHeader.jsx with SidePaneHeaderButton: the title and its subtitle, Reset
/// Filters and Hide.
struct SidePaneHeader: View {
    let title: String
    let subtitle: String
    let canReset: Bool
    var hideLabel: String = "Hide filters panel"
    let reset: () -> Void
    let hide: () -> Void

    var body: some View {
        FGSidePaneHeader(title: title, subtitle: subtitle) {
            Button("Reset Filters", action: reset).buttonStyle(.fgSidePane(primary: true)).disabled(!canReset)
            Button("Hide", action: hide).buttonStyle(.fgSidePane()).accessibilityLabel(hideLabel)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
    }
}

/// A pane's section: 16 pt above and below, a rule beneath all but the last.
struct PaneSection<Content: View>: View {
    var last = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.vertical, Metric.spacing("lg"))
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { if !last { Rectangle().fill(Palette.border).frame(height: 1) } }
    }
}

/// A section's heading row: the name in bold 13 pt, anything else on the far side.
struct PaneSectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Metric.spacing("sm")) {
            Text(title).font(Metric.font("sm", weight: .bold)).foregroundStyle(Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing
        }
        .padding(.bottom, Metric.spacing("md"))
    }
}

extension PaneSectionHeader where Trailing == EmptyView {
    init(title: String) {
        self.title = title
        trailing = EmptyView()
    }
}

/// A brand-filled toggle (the duration operator, the sort field and order).
struct BrandToggle: View {
    let title: String
    var minWidth: CGFloat = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(Metric.font("xs")).foregroundStyle(ThemeColor("color-text-inverse"))
                .padding(.vertical, Metric.spacing("sm")).padding(.horizontal, 11)
                .frame(minWidth: minWidth)
                .background(Palette.brand, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
        }
        .buttonStyle(.plain)
    }
}

/// A chip that is on or off (the time ranges).
struct FilterChip: View {
    let title: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(Metric.font("xs"))
                .foregroundStyle(active ? ThemeColor("color-text-inverse") : Palette.textMuted)
                .padding(.vertical, Metric.spacing("sm")).padding(.horizontal, 11)
                .background(active ? Palette.brand : Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(active ? Palette.brand : Palette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// components/common/FilterPickerField.jsx: the filter's name and count, and "Choose …".
struct FilterPickerField: View {
    let title: String
    let chooseLabel: String
    let count: Int
    var disabled = false
    let choose: () -> Void

    var body: some View {
        let spec = ComponentSpecs.filterPickerField
        let titleBox = spec[part: "title"] ?? spec.root
        let countBox = spec[part: "count"] ?? spec.root
        let chooseBox = spec[part: "choose"] ?? spec.root
        // With a selection the header holds the web's 44 pt filter button, so its row is that tall.
        let trigger = ComponentSpecs.iconButtonGhostSm.root
        VStack(alignment: .leading, spacing: chooseBox.y - trigger.height) {
            HStack(spacing: Metric.spacing("xs")) {
                Text(title).specText(titleBox).accessibilityAddTraits(.isHeader)
                if count > 0 {
                    FGIcon(WebIcons.filter).foregroundStyle(trigger.foreground)
                        .frame(width: trigger.width, height: trigger.height)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                Text("\(count) selected").specText(countBox)
            }
            .frame(minHeight: count > 0 ? trigger.height : 0)
            Button(count > 0 ? "\(chooseLabel) (\(count))" : chooseLabel, action: choose)
                .buttonStyle(FGSpecButtonStyle(box: chooseBox, fullWidth: true, alignment: .leading))
                .disabled(disabled)
        }
    }
}

/// components/common/CalendarHeatmap.jsx at touch size: weeks as columns of seven days (Sunday first),
/// month names above, the latest week in view; tapping a day chooses it.
struct CalendarHeatmapView: View {
    struct Cell: Identifiable {
        let date: String
        let inRange: Bool
        var id: String { date }
    }

    let days: [String]
    let level: (String) -> Int
    let label: (String) -> String
    let selected: String?
    let select: (String) -> Void
    /// The line under the calendar naming the day in focus (off on Notes).
    var showsPreview = true
    /// 24 pt cells; 20 for compactTouchTargets (a goal's timeline).
    var cellSize: CGFloat = 24
    /// A row of years above the months (showYears).
    var showsYears = false
    /// The accent palette's level colours (a goal's colour mixed into the card), instead of green.
    var accent: String?
    /// A day's markers: a milestone diamond, an event dot on an empty day, a paused outline.
    var markers: ((String) -> (milestone: Bool, event: Bool, paused: Bool))?
    /// Scrolls the latest week into view on open (CalendarHeatmap.jsx `scrollToLatest`).
    var scrollToLatest = false
    @Environment(\.colorScheme) private var scheme
    @State private var preview: String?
    @State private var scrollPosition = ScrollPosition(edge: .leading)

    static let gap: CGFloat = 4
    private static let trailingScrollThreshold = 10 // web: client/src/components/common/CalendarHeatmap.jsx scrollToLatest (11+ 24px columns overflow a phone card)
    private var size: CGFloat { cellSize }

    var body: some View {
        let (columns, months) = Self.calendar(days)
        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: Self.gap) {
                    ForEach(["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], id: \.self) { day in
                        Text(day).font(Metric.font(size: 10, weight: .medium)).foregroundStyle(Palette.textMuted).frame(height: size)
                    }
                }
                .frame(width: 30, alignment: .leading)
                .padding(.top, (showsYears ? 41 : 24) + 2)
                .accessibilityHidden(true)
                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                        if showsYears {
                            ZStack(alignment: .topLeading) {
                                ForEach(Self.years(columns), id: \.column) { year in
                                    Text(year.label).font(Metric.font(size: 10, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                                        .fixedSize().offset(x: CGFloat(year.column) * (size + Self.gap))
                                }
                            }
                            .frame(width: CGFloat(columns.count) * (size + Self.gap), height: 18, alignment: .topLeading)
                            .accessibilityHidden(true)
                        }
                        ZStack(alignment: .topLeading) {
                            ForEach(months, id: \.column) { month in
                                Text(month.label).font(Metric.font(size: 10)).foregroundStyle(Palette.textMuted)
                                    .fixedSize()
                                    .offset(x: CGFloat(month.column) * (size + Self.gap))
                            }
                        }
                        .frame(width: CGFloat(columns.count) * (size + Self.gap), height: showsYears ? 21 : 22, alignment: .topLeading)
                        .accessibilityHidden(true)
                        HStack(alignment: .top, spacing: Self.gap) {
                            ForEach(Array(columns.enumerated()), id: \.offset) { index, column in
                                VStack(spacing: Self.gap) {
                                    ForEach(column) { cell in cellView(cell) }
                                }
                                .id(index)
                            }
                        }
                    }
                    .padding(EdgeInsets(top: 2, leading: 2, bottom: 6, trailing: 2))
                }
                .scrollPosition($scrollPosition)
                .defaultScrollAnchor(scrollToLatest && columns.count > Self.trailingScrollThreshold ? .trailing : .leading)
                .onAppear {
                    if scrollToLatest && columns.count > Self.trailingScrollThreshold {
                        scrollPosition.scrollTo(edge: .trailing)
                    }
                }
                .onChange(of: columns.count) { _, count in
                    if scrollToLatest && count > Self.trailingScrollThreshold {
                        scrollPosition.scrollTo(edge: .trailing)
                    }
                }
            }
            if showsPreview {
                Text(preview.map(label) ?? selected.map(label) ?? "Focus or hover a day for details.")
                    .font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                    .frame(minHeight: 30, alignment: .topLeading)
            }
        }
    }

    @ViewBuilder private func cellView(_ cell: Cell) -> some View {
        if cell.inRange {
            let isSelected = selected == cell.date
            Button { Haptics.tick(); preview = cell.date; select(cell.date) } label: {
                RoundedRectangle(cornerRadius: 2).fill(fill(level(cell.date)))
                    .frame(width: size, height: size)
                    .overlay {
                        if let marks = markers?(cell.date) {
                            if marks.paused { RoundedRectangle(cornerRadius: 2).strokeBorder(Palette.textMuted, lineWidth: 1) }
                            if marks.milestone {
                                Rectangle().fill(Palette.textPrimary).frame(width: 5, height: 5).rotationEffect(.degrees(45))
                            } else if marks.event, level(cell.date) == 0 {
                                Circle().fill(Palette.textSecondary).frame(width: 3, height: 3)
                            }
                        }
                    }
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 3).stroke(Palette.textPrimary, lineWidth: 2).padding(-2)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label(cell.date))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            Color.clear.frame(width: size, height: size)
        }
    }

    /// The cell's colour: the accent palette when there is one (mixed 25, 45, 70 % into the card), else green.
    private func fill(_ level: Int) -> AnyShapeStyle {
        guard let accent, level > 0 else { return Self.fill(level, dark: scheme == .dark) }
        return level >= 4 ? AnyShapeStyle(Color(hex: accent)) : AnyShapeStyle(ColorMix(.hex(accent), [25, 45, 70][level - 1], "color-bg-card"))
    }

    /// A year boundary belongs to the week holding its first in-range day; one a few weeks after another joins it.
    static func years(_ columns: [[Cell]]) -> [(column: Int, label: String)] {
        var years: [(column: Int, label: String)] = []
        var previous: String?
        for (index, column) in columns.enumerated() {
            for cell in column where cell.inRange {
                let year = String(cell.date.prefix(4))
                guard year != previous else { continue }
                if let last = years.last, index - last.column < 6 {
                    years[years.count - 1].label += " / \(year)"
                } else {
                    years.append((index, year))
                }
                previous = year
            }
        }
        return years
    }

    /// The palette's levels, light and dark, from CalendarHeatmap.module.css.
    static func fill(_ level: Int, dark: Bool) -> AnyShapeStyle {
        let light = ["#b8e7c8", "#75cc98", "#38a766", "#177743"]
        let night = ["#164d3b", "#227954", "#32aa68", "#55df86"]
        guard level > 0 else { return AnyShapeStyle(ColorMix("color-text-muted", 18, "transparent")) }
        return AnyShapeStyle(Color(hex: (dark ? night : light)[min(level, 4) - 1]))
    }

    /// buildHeatmapCalendar: whole weeks from the Sunday before the first day to the Saturday after the
    /// last, and a month's name over the week its first day falls in.
    static func calendar(_ days: [String]) -> ([[Cell]], [(column: Int, label: String)]) {
        let sorted = days.sorted()
        guard let first = sorted.first, let last = sorted.last,
              let firstDate = date(first), let lastDate = date(last) else { return ([], []) }
        let calendar = utc
        let start = calendar.date(byAdding: .day, value: -(calendar.component(.weekday, from: firstDate) - 1), to: firstDate)!
        let end = calendar.date(byAdding: .day, value: 7 - calendar.component(.weekday, from: lastDate), to: lastDate)!
        var columns: [[Cell]] = []
        var months: [(column: Int, label: String)] = []
        var previousMonth: String?
        var week = start
        let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        while week <= end {
            let column = (0..<7).map { offset -> Cell in
                let day = calendar.date(byAdding: .day, value: offset, to: week)!
                return Cell(date: format(day), inRange: day >= firstDate && day <= lastDate)
            }
            if let firstIn = column.first(where: \.inRange) {
                let month = String(firstIn.date.prefix(7))
                if month != previousMonth {
                    if let previous = months.last, columns.count - previous.column < 3 { months.removeLast() }
                    months.append((columns.count, names[(Int(firstIn.date.dropFirst(5).prefix(2)) ?? 1) - 1]))
                    previousMonth = month
                }
            }
            columns.append(column)
            week = calendar.date(byAdding: .day, value: 7, to: week)!
        }
        return (columns, months)
    }

    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    static func date(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func format(_ date: Date) -> String {
        let parts = utc.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }
}

/// A row that can be ticked in a picker.
struct PickerCheck: View {
    let checked: Bool
    /// `.radioControl`: round, for a picker that takes one choice.
    var radio = false

    var body: some View {
        let radius = radio ? .infinity : Metric.radius("sm")
        RoundedRectangle(cornerRadius: radius)
            .fill(checked ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(Palette.input))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(checked ? Palette.brand : Palette.border, lineWidth: 1))
            .overlay { if checked { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white) } }
            .frame(width: 20, height: 20)
    }
}
