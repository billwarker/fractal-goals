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
    let reset: () -> Void
    let hide: () -> Void

    var body: some View {
        FGSidePaneHeader(title: title, subtitle: subtitle) {
            Button("Reset Filters", action: reset).buttonStyle(.fgSidePane(primary: true)).disabled(!canReset)
            Button("Hide", action: hide).buttonStyle(.fgSidePane()).accessibilityLabel("Hide filters panel")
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
                Text(title).specText(titleBox)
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
    @Environment(\.colorScheme) private var scheme
    @State private var preview: String?

    static let gap: CGFloat = 4
    private var size: CGFloat { cellSize }

    var body: some View {
        let (columns, months) = Self.calendar(days)
        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: Self.gap) {
                    ForEach(["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], id: \.self) { day in
                        Text(day).font(Metric.font(size: 10)).foregroundStyle(Palette.textMuted).frame(height: size)
                    }
                }
                .frame(width: 30, alignment: .leading)
                .padding(.top, (showsYears ? 41 : 24) + 2)
                .accessibilityHidden(true)
                ScrollViewReader { reader in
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
                    .onAppear { reader.scrollTo(columns.count - 1, anchor: .trailing) }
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
            Button { preview = cell.date; select(cell.date) } label: {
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

/// The filter pickers (FilterPickerModals.jsx): a dialog listing what can be chosen, with search, and
/// Clear, Cancel and Apply.
struct PickerDialog<Rows: View>: View {
    let title: String
    let placeholder: String
    @Binding var search: String
    let summary: String
    let count: Int
    let clear: () -> Void
    let cancel: () -> Void
    let apply: () -> Void
    @ViewBuilder let rows: Rows

    var body: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea().onTapGesture(perform: cancel).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(title).font(Metric.font("sm", weight: .bold)).foregroundStyle(Palette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button(action: cancel) {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.textSecondary)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
                .padding(.horizontal, Metric.spacing("lg")).padding(.vertical, Metric.spacing("md"))
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
                TextField(placeholder, text: $search)
                    .inputFont(15)
                    .padding(.horizontal, 13).frame(height: 44)
                    .background(Palette.input, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
                    .padding(Metric.spacing("lg"))
                ScrollView { VStack(alignment: .leading, spacing: Metric.spacing("sm")) { rows }.padding(.horizontal, Metric.spacing("lg")).padding(.bottom, Metric.spacing("md")) }
                VStack(alignment: .leading, spacing: 10) {
                    Text(summary).font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
                    HStack(spacing: 10) {
                        footerButton("Clear", style: .plain, action: clear).disabled(count == 0).opacity(count == 0 ? 0.5 : 1)
                        footerButton("Cancel", style: .plain, action: cancel)
                        footerButton("Apply (\(count))", style: .primary, action: apply)
                    }
                }
                .padding(Metric.spacing("lg"))
                .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
            }
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
            .paritySurface("modal")
            .padding(ComponentSpecs.modalBackdrop.root.padding.top)
            .accessibilityAddTraits(.isModal)
        }
    }

    enum Style { case plain, primary }

    private func footerButton(_ title: String, style: Style, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Metric.font("md", weight: .medium))
                .foregroundStyle(style == .primary ? ThemeColor("color-text-inverse") : Palette.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(style == .primary ? Palette.brand : Palette.card, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(style == .primary ? Palette.brand : Palette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// A row that can be ticked in a picker.
struct PickerCheck: View {
    let checked: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: Metric.radius("sm"))
            .fill(checked ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(Palette.input))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(checked ? Palette.brand : Palette.border, lineWidth: 1))
            .overlay { if checked { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white) } }
            .frame(width: 20, height: 20)
    }
}

/// Filter By Activity (ActivityFilterModal): activities by group, "Select all" on a group.
struct ActivityPicker: View {
    let activities: [JSONValue]
    let groups: [JSONValue]
    let initial: [String]
    let apply: ([String]) -> Void
    let close: () -> Void
    var title = "Filter By Activity"
    @State private var selected: Set<String> = []
    @State private var search = ""

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        let visible = activities.filter { query.isEmpty || ($0["name"]?.string ?? "").lowercased().contains(query) }
            .sorted { ($0["name"]?.string ?? "").localizedCompare($1["name"]?.string ?? "") == .orderedAscending }
        let sections = groupedSections(visible)
        PickerDialog(title: title, placeholder: "Search activities...", search: $search,
                     summary: selected.isEmpty ? "None selected" : "\(selected.count) selected", count: selected.count,
                     clear: { selected = [] }, cancel: close, apply: { apply(Array(selected)); close() }) {
            ForEach(sections, id: \.id) { section in
                HStack {
                    Text(section.name.uppercased()).font(Metric.font("2xs", weight: .bold)).tracking(0.8)
                        .foregroundStyle(Palette.textMuted)
                    Spacer()
                    if section.id != "" {
                        let ids = Set(section.items.compactMap { $0["id"]?.string })
                        let all = !ids.isEmpty && ids.isSubset(of: selected)
                        Button(all ? "All selected" : "Select all") {
                            if all { selected.subtract(ids) } else { selected.formUnion(ids) }
                        }
                        .font(Metric.font("2xs", weight: .semibold)).foregroundStyle(Palette.brand)
                    }
                }
                .padding(.top, 6)
                ForEach(section.items, id: \.self) { activity in
                    let id = activity["id"]?.string ?? ""
                    let on = selected.contains(id)
                    Button { if on { selected.remove(id) } else { selected.insert(id) } } label: {
                        HStack(alignment: .top) {
                            Text(activity["name"]?.string ?? "").font(Metric.font("sm", weight: .semibold))
                                .foregroundStyle(Palette.textPrimary).multilineTextAlignment(.leading)
                            Spacer()
                            PickerCheck(checked: on)
                        }
                        .padding(13)
                        .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
                        .background(on ? AnyShapeStyle(ColorMix("color-brand-primary", 10, "color-bg-card")) : AnyShapeStyle(Palette.cardAlt),
                                    in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Palette.brand : Palette.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Select \(activity["name"]?.string ?? "")")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .onAppear { selected = Set(initial) }
    }

    private struct Section { let id: String; let name: String; let items: [JSONValue] }

    /// Each group (with its subgroups' activities) in the groups' order, then those in no group.
    private func groupedSections(_ visible: [JSONValue]) -> [Section] {
        let ordered = groups.sorted { ($0["sort_order"]?.number ?? 0) < ($1["sort_order"]?.number ?? 0) }
        var sections = ordered.compactMap { group -> Section? in
            guard let id = group["id"]?.string else { return nil }
            let items = visible.filter { $0["group_id"]?.string == id }
            return items.isEmpty ? nil : Section(id: id, name: group["name"]?.string ?? "", items: items)
        }
        let known = Set(groups.compactMap { $0["id"]?.string })
        let loose = visible.filter { !known.contains($0["group_id"]?.string ?? "") }
        if !loose.isEmpty { sections.append(Section(id: "", name: "Ungrouped", items: loose)) }
        return sections
    }
}

/// Filter By Goal (GoalHierarchySelectionModal, multiple): the fractal's goals in tree order, indented,
/// with their icons; completed goals can be hidden.
struct GoalPicker: View {
    let options: [(goal: JSONValue, depth: Int)]
    let levels: GoalLevels
    let initial: [String]
    let apply: ([String]) -> Void
    let close: () -> Void
    @State private var selected: Set<String> = []
    @State private var search = ""
    @State private var hideCompleted = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        let dark = scheme == .dark
        PickerDialog(title: "Filter By Goal", placeholder: "Search goals", search: $search,
                     summary: selected.isEmpty ? "None selected" : "\(selected.count) selected", count: selected.count,
                     clear: { selected = [] }, cancel: close, apply: { apply(Array(selected)); close() }) {
            Button { hideCompleted.toggle() } label: {
                HStack(spacing: Metric.spacing("sm")) {
                    PickerCheck(checked: hideCompleted)
                    Text("Hide completed goals").font(Metric.font("md")).foregroundStyle(Palette.textPrimary)
                }
            }
            .buttonStyle(.plain)
            // Checkboxes on the web: toggles, on or off, to VoiceOver.
            .accessibilityAddTraits(hideCompleted ? [.isToggle, .isSelected] : .isToggle)
            .padding(.bottom, 6)
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                let goal = option.goal
                let id = goal["id"]?.string ?? ""
                let completed = goal["completed"]?.bool ?? false
                if (query.isEmpty || (goal["name"]?.string ?? "").lowercased().contains(query)) && !(hideCompleted && completed) {
                    let on = selected.contains(id)
                    let anc = ancestors(of: index)
                    let desc = descendants(of: index)
                    HStack(alignment: .center, spacing: 6) {
                        Button { if on { selected.remove(id) } else { selected.insert(id) } } label: {
                            HStack(alignment: .center, spacing: Metric.spacing("sm")) {
                                if option.depth > 0 {
                                    treeGuides(depth: option.depth, hasNextSibling: hasNextSibling(at: index))
                                }
                                PickerCheck(checked: on)
                                GoalIcon(shape: levels.icon(for: goal),
                                         color: Color(hex: completed ? levels.completedColor(dark: dark) : levels.color(for: goal, dark: dark)),
                                         secondaryColor: Color(hex: completed ? levels.completedSecondaryColor(dark: dark)
                                                                    : levels.secondaryColor(for: goal, dark: dark)),
                                         isSmart: goal["is_smart"]?.bool ?? false, size: 16)
                                Text(goal["name"]?.string ?? "").font(Metric.font("base", weight: .semibold))
                                    .foregroundStyle(Palette.textPrimary).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, Metric.spacing("xs"))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Select \(goal["name"]?.string ?? "")")
                        .accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)
                        if !anc.isEmpty {
                            let allAnc = anc.allSatisfy { selected.contains($0) }
                            Button {
                                if allAnc { selected.subtract(anc) } else { selected.formUnion(anc); selected.insert(id) }
                            } label: {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(allAnc ? Palette.brand : Palette.textMuted)
                                    .frame(width: 24, height: 24)
                                    .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Select all ancestors of \(goal["name"]?.string ?? "")")
                            .accessibilityAddTraits(allAnc ? [.isToggle, .isSelected] : .isToggle)
                        }
                        if !desc.isEmpty {
                            let allDesc = desc.allSatisfy { selected.contains($0) }
                            Button {
                                if allDesc { selected.subtract(desc) } else { selected.formUnion(desc); selected.insert(id) }
                            } label: {
                                Image(systemName: "arrow.down")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(allDesc ? Palette.brand : Palette.textMuted)
                                    .frame(width: 24, height: 24)
                                    .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Select all descendants of \(goal["name"]?.string ?? "")")
                            .accessibilityAddTraits(allDesc ? [.isToggle, .isSelected] : .isToggle)
                        }
                    }
                }
            }
        }
        .onAppear { selected = Set(initial) }
    }

    private func ancestors(of index: Int) -> [String] {
        var result: [String] = []
        var targetDepth = options[index].depth - 1
        var i = index - 1
        while i >= 0 && targetDepth >= 0 {
            if options[i].depth == targetDepth {
                if let id = options[i].goal["id"]?.string { result.append(id) }
                targetDepth -= 1
            }
            i -= 1
        }
        return result
    }

    private func descendants(of index: Int) -> [String] {
        var result: [String] = []
        let baseDepth = options[index].depth
        var i = index + 1
        while i < options.count && options[i].depth > baseDepth {
            if let id = options[i].goal["id"]?.string { result.append(id) }
            i += 1
        }
        return result
    }

    private func hasNextSibling(at index: Int) -> Bool {
        let depth = options[index].depth
        var i = index + 1
        while i < options.count {
            if options[i].depth < depth { return false }
            if options[i].depth == depth { return true }
            i += 1
        }
        return false
    }

    private func treeGuides(depth: Int, hasNextSibling: Bool) -> some View {
        HStack(spacing: 0) {
            if depth > 1 {
                ForEach(0..<(depth - 1), id: \.self) { _ in
                    Rectangle().fill(Palette.border).frame(width: 1, height: 28)
                        .frame(width: 20, alignment: .center)
                }
            }
            Canvas { context, size in
                var p = Path()
                let midX = size.width / 2
                let midY = size.height / 2
                p.move(to: CGPoint(x: midX, y: 0))
                p.addLine(to: CGPoint(x: midX, y: hasNextSibling ? size.height : midY))
                p.move(to: CGPoint(x: midX, y: midY))
                p.addLine(to: CGPoint(x: size.width, y: midY))
                context.stroke(p, with: .color(Palette.border.color(dark: scheme == .dark)), lineWidth: 1)
            }
            .frame(width: 20, height: 28)
        }
    }
}
