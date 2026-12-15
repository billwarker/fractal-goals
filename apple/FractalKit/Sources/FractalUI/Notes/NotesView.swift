import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// pages/Notes.jsx at phone width: the page header (its title and count kept for VoiceOver only), then
/// NoteTimeline.jsx's timeline: one rail through the days, sessions' notes on a bracket in the session's
/// colour, other notes on their goal's or activity's node. Show Filters is fixed along the bottom.
/// @web pages/Notes
struct NotesView: View {
    @State var model: NotesModel
    @Binding var path: [Route]
    @Environment(AppModel.self) private var app
    @Environment(\.viewport) private var viewport
    var scrolls = true
    @State private var filtersOpen = false
    @State private var picker: Picker?
    @State private var editing: FilterEdit?

    enum Picker { case activities, goals }

    enum FilterEdit {
        case create(searchText: String)
        case edit(JSONValue)
    }

    private var isWide: Bool { viewport.width >= 768 }

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(model: app.header(rootId: model.rootId), current: .notes, path: $path)
            // PageHeader with its copy visually hidden at phone width: an empty bar, 12 pt either side.
            Color.clear
                .frame(height: 24)
                // The page's 16pt grid under all of it, loading or not.
        .gridPaper()
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
                .accessibilityElement()
                .accessibilityLabel("Notes, \(model.total) note\(model.total == 1 ? "" : "s")")
                .accessibilityAddTraits(.isHeader)
            if isWide {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        NotesFilterPane(model: model, hide: {}, picker: $picker, editing: $editing)
                    }
                    .frame(width: 310)
                    .background(Palette.card)
                    .overlay(alignment: .trailing) { Rectangle().fill(Palette.border).frame(width: 1) }
                    Group {
                        if scrolls { ScrollView { timeline } } else { timeline.frame(maxHeight: .infinity, alignment: .top) }
                    }
                    .frame(maxWidth: .infinity)
                    .gridPaper()
                }
            } else {
                Group {
                    if scrolls { ScrollView { timeline } } else { timeline.frame(maxHeight: .infinity, alignment: .top) }
                }
                .gridPaper()
            }
        }
        .background(Palette.appBackground)
        .overlay(alignment: .bottom) {
            if !isWide {
                MobilePageFooter(label: filtersOpen ? "Hide Filters" : "Show Filters", expanded: filtersOpen) { filtersOpen.toggle() }
            }
        }
        .overlay {
            if !isWide {
                BottomSheet(isPresented: $filtersOpen) {
                    NotesFilterPane(model: model, hide: { filtersOpen = false }, picker: $picker, editing: $editing)
                }
            }
        }
        .overlay {
            switch picker {
            case .activities:
                FGActivityPickerModal(activities: Array(model.activities.values), groups: model.groups, initial: model.query.activityIds,
                                      apply: { model.query.activityIds = $0.sorted() }, close: { picker = nil })
            case .goals:
                FGGoalPickerModal(variant: .filter, title: "Filter By Goal", options: model.goalOptions,
                                  levels: app.goalLevels(rootId: model.rootId), initial: model.query.goalIds,
                                  searchPlaceholder: "Search goals",
                                  apply: { model.query.goalIds = $0.sorted() }, close: { picker = nil })
            case nil:
                EmptyView()
            }
        }
        .overlay {
            switch editing {
            case .create(let searchText):
                SavedFilterDialog(filter: nil, searchText: searchText, current: model.query, levels: app.goalLevels(rootId: model.rootId),
                                  submit: { try await model.createFilter(name: $0, spec: $1) }, close: { editing = nil })
            case .edit(let filter):
                SavedFilterDialog(filter: filter, searchText: "", current: model.query, levels: app.goalLevels(rootId: model.rootId),
                                  submit: { try await model.updateFilter(filter, name: $0, spec: $1) }, close: { editing = nil })
            case nil:
                EmptyView()
            }
        }
        // Speed tests: the page's content is on screen (Perf.mark("page") in UITestControl).
        .onChange(of: model.loaded, initial: true) { _, ready in
            if ready {
                DispatchQueue.main.async { Perf.finish("page") }
            }
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private var timeline: some View {
        NoteTimelineList(model: model, path: $path,
                         empty: model.query.hasActiveFilters ? "No notes match the current filters."
                             : "No notes yet. Write them on sessions, goals and program days.")
            // .timelineArea at phone width: 12 pt above, 14 on the right, the footer's height below.
            .padding(.top, Metric.spacing("md"))
            .padding(.trailing, 14)
            .padding(.bottom, 12 + MobilePageFooter.height)
    }
}

/// NoteTimeline.jsx in its timeline presentation: the days, their session groups and lone notes, and
/// Load more.
struct NoteTimelineList: View {
    let model: NotesModel
    @Binding var path: [Route]
    let empty: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !model.loaded {
                FGLoadingState(label: "Loading notes…")
            } else if model.days.isEmpty {
                Text(empty)
                    .font(Metric.font("md")).foregroundStyle(Palette.textMuted).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding(.vertical, Metric.spacing("xl"))
            }
            ForEach(Array(model.days.enumerated()), id: \.element.id) { dayIndex, day in
                DateHeaderRow(label: day.date, first: dayIndex == 0)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(day.rows.enumerated()), id: \.offset) { rowIndex, row in
                        let last = dayIndex == model.days.count - 1 && rowIndex == day.rows.count - 1
                        // .dateNotes' 6 pt gap between rows, the rail running through it.
                        if rowIndex > 0 { Rail.segment(height: 6) }
                        switch row {
                        case .session(let group):
                            SessionGroupRow(group: group, model: model, path: $path, last: last)
                        case .standalone(let note):
                            StandaloneRow(note: note, model: model, path: $path, last: last)
                        }
                    }
                }
            }
            if model.hasMore {
                Button(action: model.loadMore) {
                    Text("Load more")
                        .font(Metric.font("sm"))
                        .foregroundStyle(Palette.textSecondary)
                        .padding(.vertical, Metric.spacing("sm"))
                        .padding(.horizontal, Metric.spacing("lg"))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .padding(.top, Metric.spacing("lg"))
            }
        }
    }
}

/// The timeline's geometry (NoteTimeline.module.css): every line and indent a whole grid unit, the page grid's
/// step at phone widths (--grid-unit), so the rails sit on its lines.
enum Rail {
    static let grid: CGFloat = GridPaper.phone
    /// The rail's centre, from the feed's left edge.
    static let x: CGFloat = grid
    /// Where content starts.
    static let gap: CGFloat = grid * 2
    /// The day node at phone width (640 and below), and a lone note's.
    static let node: CGFloat = 9
    static let smallNode: CGFloat = 7
    static let treeNode: CGFloat = 18
    static let headerHeight: CGFloat = 34
    /// A line stops this far short of a node on it (useTimelineLineGaps' NODE_GAP).
    static let nodeGap: CGFloat = 3

    static var color: ColorMix { ColorMix("color-border", 90, "transparent") }

    /// A stretch of rail with no node on it.
    static func segment(height: CGFloat) -> some View {
        Line(gaps: []).stroke(color, lineWidth: 1).frame(width: 1, height: height)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, x - 0.5)
    }

    /// A vertical line down the middle of its frame, broken over each gap (from, to) measured from its top;
    /// `start` and `end` trim it at the rail's two ends.
    struct Line: Shape {
        var gaps: [(CGFloat, CGFloat)]
        var start: CGFloat = 0
        var end: CGFloat = 0

        func path(in rect: CGRect) -> Path {
            var path = Path()
            var y = rect.minY + start
            for (from, to) in gaps.sorted(by: { $0.0 < $1.0 }) {
                if from > y {
                    path.move(to: CGPoint(x: rect.midX, y: y))
                    path.addLine(to: CGPoint(x: rect.midX, y: rect.minY + from))
                }
                y = max(y, rect.minY + to)
            }
            if rect.maxY - end > y {
                path.move(to: CGPoint(x: rect.midX, y: y))
                path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - end))
            }
            return path
        }
    }
}

extension View {
    /// Draws the rail down this row's left, broken around a node `nodeTop` to `nodeBottom` from the top.
    func onRail(node: (CGFloat, CGFloat)? = nil, first: Bool = false, last: Bool = false) -> some View {
        background(alignment: .topLeading) {
            GeometryReader { box in
                Rail.Line(gaps: node.map { [($0.0 - Rail.nodeGap, $0.1 + Rail.nodeGap)] } ?? [],
                          start: first ? 6 : 0, end: last ? 6 : 0)
                    .stroke(Rail.color, lineWidth: 1)
                    .frame(width: 1, height: box.size.height)
                    .offset(x: Rail.x - 0.5)
            }
        }
    }
}

/// A day: its date one grid unit right of the rail, a hollow node on the rail level with it.
struct DateHeaderRow: View {
    let label: String
    let first: Bool

    var body: some View {
        let top: CGFloat = first ? 4 : 18
        let center = top + 18.6 / 2
        Text(label)
            .font(Metric.font("xs", weight: .semibold))
            .tracking(0.48)
            .foregroundStyle(Palette.textSecondary)
            .lineHeight(12, 18.6)
            .padding(.top, top)
            .padding(.bottom, Metric.spacing("sm"))
            .padding(.leading, Rail.gap)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topLeading) {
                Circle().strokeBorder(Palette.textMuted, lineWidth: 2)
                    .frame(width: Rail.node, height: Rail.node)
                    .offset(x: Rail.x - Rail.node / 2, y: center - Rail.node / 2)
            }
            .onRail(node: (center - Rail.node / 2, center + Rail.node / 2), first: first)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A rail node holding a category icon (.treeNode): a rounded square in its colour.
struct TreeNode<Icon: View>: View {
    let color: ColorMix.Source
    @ViewBuilder let icon: Icon

    var body: some View {
        icon
            .frame(width: Rail.treeNode, height: Rail.treeNode)
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(ColorMix(color, 55, "color-border"), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// The spans of a session's bracket that its activity nodes stand on, from the bracket's top.
struct BracketGaps: PreferenceKey {
    static let space = "session-bracket"
    static let defaultValue: [ClosedRange<CGFloat>] = []
    static func reduce(value: inout [ClosedRange<CGFloat>], nextValue: () -> [ClosedRange<CGFloat>]) { value += nextValue() }
}

/// A run of one session's notes: the session's node on the rail and its badge, then its notes on a
/// bracket in its colour, a note's activity on a lightning node on that bracket.
struct SessionGroupRow: View {
    let group: NoteTimelineDay.SessionGroup
    let model: NotesModel
    @Binding var path: [Route]
    let last: Bool

    var body: some View {
        let tint: ColorMix.Source = group.color.map { .hex($0) } ?? "color-text-muted"
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Metric.spacing("sm")) {
                Button { path.append(.page("/\(group.rootId ?? model.rootId)/session/\(group.sessionId)")) } label: {
                    FeedTemplateBadge(name: group.name, color: group.color ?? SessionTime.defaultTemplateColor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open session \(group.name)")
                Spacer(minLength: 0)
                Text("\(group.count) \(group.count == 1 ? "note" : "notes")")
                    .font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
            }
            .frame(minHeight: Rail.headerHeight)
            .overlay(alignment: .leading) {
                TreeNode(color: tint) { TimerIcon().stroke(ColorMix(tint, 100, "transparent"), style: StrokeStyle(lineWidth: 1.8 / 2, lineCap: .round, lineJoin: .round)).frame(width: 12, height: 12) }
                    .offset(x: Rail.x - Rail.gap - Rail.treeNode / 2)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(group.runs.enumerated()), id: \.offset) { index, run in
                    if let first = run.notes.first {
                        if run.instanceId == nil {
                            NoteCardView(content: model.card(first, suppressSession: true), model: model, path: $path,
                                         separator: index < group.runs.count - 1)
                        } else {
                            ActivityBranchView(run: run, model: model, path: $path, separator: index < group.runs.count - 1)
                        }
                    }
                }
            }
            .padding(.leading, Rail.grid)
            .coordinateSpace(.named(BracketGaps.space))
            // .sessionNotes::before: the bracket, broken around each activity's node on it (useTimelineLineGaps).
            .backgroundPreferenceValue(BracketGaps.self) { gaps in
                GeometryReader { box in
                    Rail.Line(gaps: gaps.map { ($0.lowerBound, $0.upperBound) })
                        .stroke(ColorMix(tint, 45, "transparent"), lineWidth: 2)
                        .frame(width: 2, height: box.size.height)
                        .offset(x: -1)
                }
            }
        }
        .padding(.top, Metric.spacing("2xs"))
        .padding(.bottom, 6)
        .padding(.leading, Rail.gap)
        .onRail(node: (2 + Rail.headerHeight / 2 - Rail.treeNode / 2, 2 + Rail.headerHeight / 2 + Rail.treeNode / 2), last: last)
    }
}

/// Notes on one activity instance within a session: a lightning node on the session's bracket, and when
/// there are several, one header naming the activity above them.
struct ActivityBranchView: View {
    let run: NoteTimelineDay.InstanceRun
    let model: NotesModel
    @Binding var path: [Route]
    let separator: Bool

    var body: some View {
        let grouped = run.notes.count > 1
        Group {
            if grouped, let first = run.notes.first {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: Metric.spacing("sm")) {
                        Text(first["activity_definition_name"]?.string ?? "Activity")
                            .font(Metric.font("sm", weight: .bold)).foregroundStyle(Palette.textPrimary).lineLimit(1)
                        Spacer(minLength: 0)
                        Text("\(run.notes.count) notes").font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
                    }
                    let header = model.card(Self.withoutSet(first), suppressSession: true)
                    NoteContextLineView(content: header, path: $path)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(run.notes.enumerated()), id: \.offset) { index, note in
                            NoteCardView(content: model.card(note, suppressSession: true, suppressActivity: true),
                                         model: model, path: $path, separator: index < run.notes.count - 1)
                        }
                    }
                    .padding(.leading, Rail.grid - 1)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(ColorMix("color-border", 80, "transparent")).frame(width: 2)
                    }
                    .padding(.leading, -1)
                }
                .padding(.top, 10)
                .padding(.bottom, Metric.spacing("xs"))
            } else if let note = run.notes.first {
                NoteCardView(content: model.card(note, suppressSession: true), model: model, path: $path,
                             separator: separator)
            }
        }
        .overlay(alignment: .topLeading) {
            TreeNode(color: "color-text-secondary") { LightningIcon().fill(Palette.textSecondary).frame(width: 12, height: 12) }
                .offset(x: -Rail.grid - Rail.treeNode / 2, y: nodeTop)
        }
        // Where the node stands on the session's bracket, so the bracket breaks around it.
        .background {
            GeometryReader { box in
                let top = box.frame(in: .named(BracketGaps.space)).minY + nodeTop
                Color.clear.preference(key: BracketGaps.self, value: [(top - Rail.nodeGap)...(top + Rail.treeNode + Rail.nodeGap)])
            }
        }
    }

    private var nodeTop: CGFloat { run.notes.count > 1 ? 10 : 14 }

    /// The instance's values with no single note's set marked.
    static func withoutSet(_ note: JSONValue) -> JSONValue {
        guard var fields = note.object else { return note }
        fields["activity_set_id"] = .null
        fields["set_metrics"] = .null
        return .object(fields)
    }
}

/// A note outside any session, on its goal's, activity's or program's node, else a small hollow one.
struct StandaloneRow: View {
    let note: JSONValue
    let model: NotesModel
    @Binding var path: [Route]
    let last: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let node = nodeView
        NoteCardView(content: model.card(note), model: model, path: $path, separator: false)
            .padding(.leading, Rail.gap)
            .overlay(alignment: .topLeading) {
                if let node {
                    node.offset(x: Rail.x - Rail.treeNode / 2, y: 14)
                } else {
                    Circle().strokeBorder(Palette.textMuted, lineWidth: 1.5)
                        .frame(width: Rail.smallNode, height: Rail.smallNode)
                        .offset(x: Rail.x - Rail.smallNode / 2, y: 20)
                }
            }
            .onRail(node: node != nil ? (14, 14 + Rail.treeNode) : (20, 20 + Rail.smallNode), last: last)
    }

    private var nodeView: AnyView? {
        let dark = scheme == .dark
        if let type = note["goal_type"]?.string, note["context_type"]?.string == "goal" {
            let levels = app.goalLevels(rootId: model.rootId)
            let completed = note["goal_completed"]?.bool == true || note["note_kind"]?.string == "goal_completion"
            let goal: JSONValue = ["type": .string(type)]
            let color = completed ? levels.completedColor(dark: dark) : levels.color(for: goal, dark: dark)
            let secondary = completed ? levels.completedSecondaryColor(dark: dark) : levels.secondaryColor(for: goal, dark: dark)
            return AnyView(TreeNode(color: .hex(color)) {
                GoalIcon(shape: levels.icon(for: goal), color: Color(hex: color), secondaryColor: Color(hex: secondary),
                         isSmart: false, size: 12)
            })
        }
        if note["activity_definition_id"]?.string != nil {
            return AnyView(TreeNode(color: "color-text-secondary") {
                LightningIcon().fill(Palette.textSecondary).frame(width: 12, height: 12)
            })
        }
        let context = note["context_type"]?.string
        if context == "program" || context == "program_date" {
            let color = note["program_color"]?.string
            let source: ColorMix.Source = color.map { .hex($0) } ?? "color-text-secondary"
            return AnyView(TreeNode(color: source) {
                CalendarIcon().stroke(ColorMix(source, 100, "transparent"), style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
                    .frame(width: 12, height: 12)
            })
        }
        return nil
    }
}

/// SessionTemplateNameBadge at its "feed" size: 11 pt, 18 pt tall.
struct FeedTemplateBadge: View {
    let name: String
    let color: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let mark = ThemeColors.adapt(color, dark: dark)
        Text(name)
            .font(Metric.font("2xs", weight: .semibold))
            .foregroundStyle(Color(hex: ThemeColors.adapt(color, dark: dark, minContrast: 5.5)))
            .lineLimit(2)
            .padding(.vertical, Metric.spacing("2xs"))
            .padding(.horizontal, Metric.spacing("sm"))
            .frame(minHeight: 18)
            .background(ColorMix(.hex(mark), 10, "color-bg-card"), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Color(hex: mark), lineWidth: 1))
    }
}
