import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// NotesFilterControls.module.css and FilterModal.module.css one-off sizes not on the token scale.
private enum NotesFilterWeb {
    static let radius: CGFloat = 6
    static let checkRadius: CGFloat = 3
    static let sectionGap: CGFloat = 10
    static let chipGap: CGFloat = 6
    static let fieldPadding: CGFloat = 10
    static let headerPull: CGFloat = -2
    static let savedHeaderPull: CGFloat = -12
    static let inputHeight: CGFloat = 36
    static let inputButtonWidth: CGFloat = 34
    static let compactInputHeight: CGFloat = 34
    static let conditionMatchWidth: CGFloat = 112 // web: client/src/components/notes/page/NotesFilters.module.css .opSelect
    static let chipHeight: CGFloat = 30
    static let linkHeight: CGFloat = 28
    static let savedChipHeight: CGFloat = 26
    static let savedMenuSize: CGFloat = 22
    static let checkBoxSize: CGFloat = 14
    static let categoryIconSize: CGFloat = 13
    static let linkCheckSize: CGFloat = 16
    static let iconFontSize: CGFloat = 15
    static let chipFontSize: CGFloat = 12.5
    static let hintFontSize: CGFloat = 11.5
    static let dialogBodyExtra: CGFloat = 7.5
}

/// pages/Notes.jsx's filter panel in its phone sheet (NotesFilterControls.jsx): the heatmap, search,
/// saved filters, categories, and the activity and goal filters.
struct NotesFilterPane: View {
    @Bindable var model: NotesModel
    let hide: () -> Void
    @Binding var picker: NotesView.Picker?
    @Binding var editing: NotesView.FilterEdit?
    @State private var search = ""
    @State private var confirmDelete: JSONValue?
    @State private var error: String?
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            SidePaneHeader(title: "Filters", subtitle: "\(model.total) note\(model.total == 1 ? "" : "s") shown",
                           canReset: model.query.hasActiveFilters,
                           reset: { model.query = NoteQuery(); search = "" }, hide: hide)
            ScrollView {
                VStack(spacing: 0) {
                    heatmapSection
                    PaneSection {
                        PaneSectionHeader(title: "Search").padding(.bottom, NotesFilterWeb.headerPull)
                        searchField
                    }
                    savedSection
                    categorySection
                    PaneSection {
                        FilterPickerField(title: "Activities", chooseLabel: "Choose Activities", count: model.query.activityIds.count) {
                            picker = .activities
                        }
                    }
                    PaneSection(last: true) {
                        FilterPickerField(title: "Goals", chooseLabel: "Choose Goals", count: model.query.goalIds.count) {
                            picker = .goals
                        }
                    }
                }
                .padding(.horizontal, Metric.spacing("lg"))
                .padding(.bottom, Metric.spacing("xl"))
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear { search = model.query.text }
        // SearchField commits once typing pauses, so each keystroke doesn't refilter.
        .task(id: search) {
            guard search != model.query.text else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            model.query.text = search
        }
        .onChange(of: model.query.text) { _, text in if text != search { search = text } }
    }

    private var heatmapSection: some View {
        PaneSection {
            PaneSectionHeader(title: "Notes Heatmap") {
                if model.query.day != nil {
                    Button("Show all days") { model.query.day = nil }
                        .font(Metric.font(size: NotesFilterWeb.chipFontSize, weight: .semibold))
                        .foregroundStyle(Palette.brand).frame(minHeight: NotesFilterWeb.linkHeight)
                }
            }
            .padding(.bottom, NotesFilterWeb.headerPull)
            VStack(alignment: .leading, spacing: NotesFilterWeb.sectionGap) {
                if let day = model.query.day {
                    Text("Showing \(NoteCardContent.literalDate(day))").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                }
                if let heatmap = model.heatmap {
                    Text(heatmap.totalSessions > 0
                         ? "\(heatmap.totalSessions) note\(heatmap.totalSessions == 1 ? "" : "s") since \(heatmap.rangeStart)"
                         : "No matching notes yet.")
                        .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    if heatmap.totalSessions > 0 {
                        let byDate = Dictionary(heatmap.days.map { ($0.date, $0) }, uniquingKeysWith: { first, _ in first })
                        CalendarHeatmapView(
                            days: heatmap.days.map(\.date),
                            level: { byDate[$0].map(heatmap.level) ?? 0 },
                            label: { date in
                                let count = byDate[date]?.count ?? 0
                                return "\(date): \(count) note\(count == 1 ? "" : "s")"
                            },
                            selected: model.query.day,
                            select: { date in
                                model.query.day = date == model.query.day || (byDate[date]?.count ?? 0) == 0 ? nil : date
                            },
                            showsPreview: false)
                    }
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 0) {
            TextField("Words or \"a phrase\"", text: $search)
                .inputFont(13)
                .submitLabel(.search)
                .onSubmit { model.query.text = search }
                .padding(.horizontal, NotesFilterWeb.fieldPadding)
                .frame(minHeight: NotesFilterWeb.inputHeight)
                .accessibilityLabel("Search notes")
            Button { editing = .create(searchText: search) } label: {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.system(size: NotesFilterWeb.iconFontSize)).foregroundStyle(Palette.textSecondary)
                    .frame(width: NotesFilterWeb.inputButtonWidth, height: NotesFilterWeb.inputHeight)
                    .overlay(alignment: .leading) { Rectangle().fill(Palette.border).frame(width: 1) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Create filter")
        }
        .background(Palette.input, in: RoundedRectangle(cornerRadius: NotesFilterWeb.radius))
        .overlay(RoundedRectangle(cornerRadius: NotesFilterWeb.radius).strokeBorder(Palette.border, lineWidth: 1))
    }

    private var savedSection: some View {
        PaneSection {
            VStack(alignment: .leading, spacing: NotesFilterWeb.sectionGap) {
                PaneSectionHeader(title: "Saved Filters").padding(.bottom, NotesFilterWeb.savedHeaderPull)
                if model.savedFilters.isEmpty {
                    Text("Use the filter button in the search bar to save a search you want to reuse.")
                        .font(Metric.font(size: NotesFilterWeb.hintFontSize)).foregroundStyle(Palette.textMuted)
                } else {
                    FlowLayout(spacing: NotesFilterWeb.chipGap, lineSpacing: NotesFilterWeb.chipGap) {
                        ForEach(Array(model.savedFilters.enumerated()), id: \.offset) { _, filter in savedChip(filter) }
                    }
                }
                if model.query.savedFilterIds.count > 1 {
                    Text("Showing notes that match all selected filters.")
                        .font(Metric.font(size: NotesFilterWeb.hintFontSize)).foregroundStyle(Palette.textMuted)
                }
                if let filter = confirmDelete {
                    FlowLayout(spacing: NotesFilterWeb.chipGap, lineSpacing: NotesFilterWeb.chipGap) {
                        Text("Delete the “\(filter["name"]?.string ?? "")” filter? Notes are not affected.")
                            .font(Metric.font(size: NotesFilterWeb.hintFontSize)).foregroundStyle(Palette.textMuted)
                        Button("Delete", role: .destructive) {
                            Task {
                                do {
                                    try await model.deleteFilter(filter)
                                    Haptics.destructive()
                                    confirmDelete = nil
                                } catch { self.error = (error as? APIError)?.message ?? "Something went wrong. Try again." }
                            }
                        }
                        .font(Metric.font("xs", weight: .semibold))
                        Button("Cancel") { confirmDelete = nil }.font(Metric.font("xs"))
                    }
                }
                if let error { Text(error).font(Metric.font("xs")).foregroundStyle(Palette.danger) }
            }
        }
    }

    private func savedChip(_ filter: JSONValue) -> some View {
        let id = filter["id"]?.string ?? ""
        let active = model.query.savedFilterIds.contains(id)
        return HStack(spacing: 0) {
            Button {
                if active { model.query.savedFilterIds.removeAll { $0 == id } } else { model.query.savedFilterIds.append(id) }
            } label: {
                Text(filter["name"]?.string ?? "").font(Metric.font("xs", weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? Palette.textPrimary : Palette.textSecondary).lineLimit(1)
                    .padding(.leading, NotesFilterWeb.fieldPadding).padding(.trailing, Metric.spacing("2xs"))
                    .frame(minHeight: NotesFilterWeb.savedChipHeight)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(active ? .isSelected : [])
            Menu {
                Button("Edit") { editing = .edit(filter) }
                Button("Delete", role: .destructive) { confirmDelete = filter }
            } label: {
                Text("···").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    .frame(minWidth: NotesFilterWeb.savedMenuSize, minHeight: NotesFilterWeb.savedMenuSize)
                    .padding(.trailing, Metric.spacing("2xs"))
            }
            .accessibilityLabel("\(filter["name"]?.string ?? "") options")
        }
        .background(active ? AnyShapeStyle(ColorMix("color-brand-primary", 16, "color-bg-input")) : AnyShapeStyle(Palette.input),
                    in: Capsule())
        .overlay(Capsule().strokeBorder(active ? Palette.brand : Palette.border, lineWidth: 1))
    }

    private var categorySection: some View {
        PaneSection {
            PaneSectionHeader(title: "Categories") {
                if model.query.categories.isEmpty {
                    Text("Any").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                } else {
                    Button("Clear") { model.query.categories = [] }
                        .font(Metric.font(size: NotesFilterWeb.chipFontSize, weight: .semibold))
                        .foregroundStyle(Palette.brand).frame(minHeight: NotesFilterWeb.linkHeight)
                }
            }
            .padding(.bottom, NotesFilterWeb.headerPull)
            CategoryPicker(value: $model.query.categories, levels: app.goalLevels(rootId: model.rootId))
        }
    }
}

/// CategoryPicker.jsx: Goals, Sessions and Programs as independent toggles, each with its rail icon.
struct CategoryPicker: View {
    @Binding var value: [String]
    let levels: GoalLevels

    var body: some View {
        FlowLayout(spacing: NotesFilterWeb.chipGap, lineSpacing: NotesFilterWeb.chipGap) {
            ForEach(NoteCategories.categories, id: \.value) { category in
                let selected = value.contains(category.value)
                Button {
                    if selected { value.removeAll { $0 == category.value } } else { value.append(category.value) }
                } label: {
                    HStack(spacing: NotesFilterWeb.chipGap) {
                        Text(selected ? "✓" : "").font(Metric.font("2xs", weight: .bold)).foregroundStyle(Palette.brand)
                            .frame(width: NotesFilterWeb.checkBoxSize, height: NotesFilterWeb.checkBoxSize)
                            .overlay(RoundedRectangle(cornerRadius: NotesFilterWeb.checkRadius)
                                .strokeBorder(selected ? Palette.brand : Palette.border, lineWidth: 1))
                        icon(category.value).frame(width: NotesFilterWeb.categoryIconSize, height: NotesFilterWeb.categoryIconSize)
                        Text(category.label).font(Metric.font(size: NotesFilterWeb.chipFontSize))
                            .foregroundStyle(selected ? Palette.textPrimary : Palette.textSecondary)
                    }
                    .padding(.horizontal, NotesFilterWeb.fieldPadding)
                    .frame(minHeight: NotesFilterWeb.chipHeight)
                    .background(selected ? AnyShapeStyle(ColorMix("color-brand-primary", 12, "color-bg-input")) : AnyShapeStyle(Palette.input),
                                in: RoundedRectangle(cornerRadius: NotesFilterWeb.radius))
                    .overlay(RoundedRectangle(cornerRadius: NotesFilterWeb.radius)
                        .strokeBorder(selected ? Palette.brand : Palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private func icon(_ category: String) -> some View {
        switch category {
        case "goals":
            GoalIcon(shape: levels.icon(for: ["type": "UltimateGoal"]), color: Palette.textSecondary.color(dark: false),
                     secondaryColor: .clear, isSmart: false, size: NotesFilterWeb.categoryIconSize)
                .foregroundStyle(Palette.textSecondary)
        case "sessions":
            TimerIcon().stroke(Palette.textSecondary, style: StrokeStyle(lineWidth: 1.8 * 13 / 24, lineCap: .round, lineJoin: .round))
        default:
            CalendarIcon().stroke(Palette.textSecondary, style: StrokeStyle(lineWidth: 2 * 13 / 24, lineCap: .round, lineJoin: .round))
        }
    }
}

/// FilterModal.jsx: create or edit a saved filter — keyword conditions (contains, or equals a whole word
/// or phrase) matched all or any, categories, and the goal and activity filters it was made with.
/// @web notes/page/FilterModal
struct SavedFilterDialog: View {
    struct Row: Identifiable {
        let id = UUID()
        var op = "contains"
        var value = ""
    }

    let filter: JSONValue?
    let searchText: String
    let current: NoteQuery
    let levels: GoalLevels
    let submit: (String, NoteFilterSpec) async throws -> Void
    let close: () -> Void
    @State private var name = ""
    @State private var rows: [Row] = []
    @State private var matchAny = false
    @State private var categories: [String] = []
    @State private var includeLinks = false
    @State private var error: String?
    @State private var busy = false

    private var links: (goals: [String], activities: [String], groups: [String]) {
        if let filter {
            let spec = NoteFilterSpec(stored: filter["spec"])
            return (spec.goalIds, spec.activityIds, spec.groupIds)
        }
        return (current.goalIds, current.activityIds, [])
    }

    private var spec: NoteFilterSpec {
        var spec = NoteFilterSpec()
        spec.conditions = rows.compactMap { row in
            let value = row.value.trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : .init(op: row.op, value: value)
        }
        spec.matchAny = matchAny && spec.conditions.count > 1
        spec.categories = categories
        if includeLinks {
            spec.goalIds = links.goals
            spec.activityIds = links.activities
            spec.groupIds = links.groups
        }
        return spec
    }

    var body: some View {
        let links = links
        let activityCount = links.activities.count + links.groups.count
        let hasLinks = !links.goals.isEmpty || activityCount > 0
        let plural = { (count: Int, one: String, many: String) in "\(count) \(count == 1 ? one : many)" }
        let linkLabel = [links.goals.isEmpty ? nil : plural(links.goals.count, "goal", "goals"),
                         activityCount == 0 ? nil : plural(activityCount, "activity", "activities")]
            .compactMap { $0 }.joined(separator: " and ")
        let edge = ComponentSpecs.modalBackdrop.root.padding.top
        ZStack {
            FGModalBackdrop(close: close)
            FGModalPanel {
                VStack(alignment: .leading, spacing: 0) {
                    let header = ComponentSpecs.modalCard[part: "header"] ?? ComponentSpecs.modalCard.root
                    let titleBox = ComponentSpecs.modalCard[part: "title"] ?? ComponentSpecs.modalCard.root
                    let closeBox = ComponentSpecs.modalCard[part: "close"] ?? ComponentSpecs.modalCard.root
                    let panel = ComponentSpecs.modalCard[part: "panel"] ?? ComponentSpecs.modalCard.root
                    HStack {
                        Text(filter == nil ? "Create filter" : "Edit filter")
                            .specText(titleBox).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button(action: close) { FGIcon(WebIcons.close, size: 18) }
                            .buttonStyle(.fgIcon(.danger))
                            .foregroundStyle(closeBox.foreground)
                            .accessibilityLabel("Close")
                    }
                    .padding(header.padding)
                    Rectangle().fill(panel.border ?? .clear).frame(height: panel.borderWidth)
                    FittingScroll {
                        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
                            FGTextField("Name", text: $name, placeholder: "e.g. Form cues")
                                .onChange(of: name) { _, text in if text.count > 60 { name = String(text.prefix(60)) } }
                            field("Note text") {
                                VStack(alignment: .leading, spacing: NotesFilterWeb.chipGap) {
                                    ForEach($rows) { $row in
                                        // Named as the web names them: "Condition 1 match", "Condition 1 text".
                                        let number = (rows.firstIndex { $0.id == row.id } ?? 0) + 1
                                        HStack(spacing: NotesFilterWeb.chipGap) {
                                            Menu {
                                                Button("contains") { row.op = "contains" }
                                                Button("equals") { row.op = "equals" }
                                            } label: {
                                                Text(row.op).font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                                                    .padding(.horizontal, Metric.spacing("sm"))
                                                    .frame(minWidth: NotesFilterWeb.conditionMatchWidth, minHeight: NotesFilterWeb.compactInputHeight, alignment: .leading)
                                                    .background(Palette.input, in: RoundedRectangle(cornerRadius: NotesFilterWeb.radius))
                                                    .overlay(RoundedRectangle(cornerRadius: NotesFilterWeb.radius)
                                                        .strokeBorder(Palette.border, lineWidth: 1))
                                            }
                                            .accessibilityLabel("Condition \(number) match")
                                            .accessibilityValue(row.op)
                                            TextField(row.op == "equals" ? "a whole word or phrase" : "any text", text: $row.value)
                                                .inputFont(13).inputBox(height: NotesFilterWeb.compactInputHeight)
                                                .accessibilityLabel("Condition \(number) text")
                                            if rows.count > 1 {
                                                Button { rows.removeAll { $0.id == row.id } } label: {
                                                    Text("×").font(Metric.font("xl")).foregroundStyle(Palette.textMuted)
                                                        .frame(width: NotesFilterWeb.compactInputHeight, height: NotesFilterWeb.compactInputHeight)
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityLabel("Remove condition")
                                            }
                                        }
                                    }
                                    HStack {
                                        if rows.count < 10 {
                                            Button("+ Add condition") { rows.append(Row()) }
                                                .font(Metric.font(size: NotesFilterWeb.chipFontSize, weight: .semibold))
                                                .foregroundStyle(Palette.brand).frame(minHeight: NotesFilterWeb.linkHeight)
                                        }
                                        Spacer()
                                        if spec.conditions.count > 1 || (matchAny && rows.filter { !$0.value.isEmpty }.count > 1) {
                                            segments
                                        }
                                    }
                                    Text("“Equals” matches a whole word or phrase, so “lock” won’t match “lockout”.")
                                        .font(Metric.font(size: NotesFilterWeb.hintFontSize)).foregroundStyle(Palette.textMuted)
                                }
                            }
                            field("Categories (none selected means any)") { CategoryPicker(value: $categories, levels: levels) }
                            if hasLinks {
                                Button { includeLinks.toggle() } label: {
                                    HStack(spacing: Metric.spacing("sm")) {
                                        PickerCheck(checked: includeLinks).scaleEffect(0.8)
                                            .frame(width: NotesFilterWeb.linkCheckSize, height: NotesFilterWeb.linkCheckSize)
                                        Text(filter == nil ? "Also match the current \(linkLabel)" : "Keep its \(linkLabel) filter")
                                            .font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                            if spec.isEmpty {
                                Text("Add some text or choose a category to save a filter.")
                                    .font(Metric.font(size: NotesFilterWeb.hintFontSize)).foregroundStyle(Palette.textMuted)
                            }
                            if let error { Text(error).font(Metric.font("xs")).foregroundStyle(Palette.danger) }
                        }
                        .padding(.horizontal, Metric.spacing("lg") + Metric.spacing("md"))
                        .padding(.vertical, Metric.spacing("xs"))
                    }
                    FGModalFooter {
                        Button("Cancel", action: close).buttonStyle(.fg(.secondary)).disabled(busy)
                        Button(filter == nil ? "Create filter" : "Save changes", action: save).buttonStyle(.fg(.primary))
                            .disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty || spec.isEmpty)
                    }
                    .padding(.horizontal, Metric.spacing("lg"))
                    .padding(.vertical, ComponentSpecs.modalFooterRight.root.padding.top + Metric.spacing("2xs"))
                }
            }
            .paritySurface("modal")
            .padding(edge)
            .accessibilityAddTraits(.isModal)
        }
        .onAppear(perform: start)
    }

    private var segments: some View {
        HStack(spacing: Metric.spacing("2xs")) {
            ForEach([(false, "Match all (AND)"), (true, "Match any (OR)")], id: \.0) { value, label in
                Button { matchAny = value } label: {
                    Text(label).font(Metric.font(size: NotesFilterWeb.chipFontSize, weight: matchAny == value ? .semibold : .regular))
                        .foregroundStyle(matchAny == value ? Palette.textPrimary : Palette.textSecondary)
                        .padding(.horizontal, NotesFilterWeb.fieldPadding).frame(minHeight: NotesFilterWeb.chipHeight)
                        .background(matchAny == value ? AnyShapeStyle(ThemeColor("color-bg-surface")) : AnyShapeStyle(.clear),
                                    in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(matchAny == value ? .isSelected : [])
            }
        }
        .padding(Metric.spacing("2xs"))
        .background(Palette.input, in: RoundedRectangle(cornerRadius: NotesFilterWeb.radius))
        .overlay(RoundedRectangle(cornerRadius: NotesFilterWeb.radius).strokeBorder(Palette.border, lineWidth: 1))
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: NotesFilterWeb.chipGap) {
            Text(label).font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
            content()
        }
    }

    /// The conditions to start from: a saved filter's own, its older quick-search text, or the search box.
    private func start() {
        let spec = filter.map { NoteFilterSpec(stored: $0["spec"]) }
        name = filter?["name"]?.string ?? ""
        rows = (spec?.conditions ?? []).map { Row(op: $0.op, value: $0.value) }
            + NoteFilterSpec.terms(spec?.text ?? "").map { Row(value: $0) }
            + NoteFilterSpec.terms(searchText).map { Row(value: $0) }
        if rows.isEmpty { rows = [Row()] }
        matchAny = spec?.matchAny ?? false
        categories = filter == nil ? current.categories : spec?.categories ?? []
        includeLinks = !links.goals.isEmpty || !links.activities.isEmpty || !links.groups.isEmpty
    }

    private func save() {
        busy = true
        error = nil
        Task {
            do {
                try await submit(name.trimmingCharacters(in: .whitespaces), spec)
                Haptics.add()
                close()
            } catch {
                self.error = (error as? APIError)?.message ?? "The filter could not be saved. Try again."
            }
            busy = false
        }
    }
}

extension View {
    /// A text input on the web's input surface.
    func inputBox(height: CGFloat = NotesFilterWeb.inputHeight) -> some View {
        padding(.horizontal, NotesFilterWeb.fieldPadding)
            .frame(minHeight: height)
            .background(Palette.input, in: RoundedRectangle(cornerRadius: NotesFilterWeb.radius))
            .overlay(RoundedRectangle(cornerRadius: NotesFilterWeb.radius).strokeBorder(Palette.border, lineWidth: 1))
    }
}
