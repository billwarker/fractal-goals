import Charts
import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// pages/Analytics.jsx at phone width: the view's name, Save and Saved Analytics; one chart window with
/// home and back, the category cards, the category's chart cards, then the chart and its controls.
struct AnalyticsView: View {
    @State var model: AnalyticsModel
    @Binding var path: [Route]
    @Environment(AppModel.self) private var app
    @State private var savedOpen = false
    @State private var naming = false
    @State private var name = ""
    @State private var failure: String?
    @State private var filtersOpen = false
    @State private var picker: Picker?
    @State private var extraPanes: [AnalyticsModel] = []
    @State private var activePaneIndex = 0
    /// ProfileWindow's isHeaderMinimized, per window.
    @State private var minimizedPanes: Set<ObjectIdentifier> = []
    /// The window whose split menu is open.
    @State private var splitMenuPane: ObjectIdentifier?
    @State private var consoleOpen = false
    @State private var settingGoal = false
    @State private var annotationsOpen = false
    @State private var annotations: [(date: String, text: String)] = []

    enum Picker { case goals, activities, tags }

    private var activeModel: AnalyticsModel {
        activePaneIndex > 0 && activePaneIndex - 1 < extraPanes.count ? extraPanes[activePaneIndex - 1] : model
    }

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(model: app.header(rootId: model.rootId), current: .analytics, path: $path)
            header
            ScrollView {
                VStack(spacing: Metric.spacing("lg")) {
                    window(for: model, paneIndex: 0, removable: false)
                    ForEach(Array(extraPanes.enumerated()), id: \.offset) { idx, pane in
                        window(for: pane, paneIndex: idx + 1, removable: true)
                            .task { await pane.observe() }
                    }
                }
                .padding(.horizontal, AnalyticsWeb.windowInsetH).padding(.top, Metric.spacing("lg")).padding(.bottom, MobilePageFooter.height + 16)
            }
            .gridPaper()
            .refreshable { await model.refresh() }
        }
        .background(Palette.appBackground)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .task { await model.observe() }
        .overlay(alignment: .bottom) {
            MobilePageFooter(label: filtersOpen ? "Hide Sidebar" : "Show Sidebar", expanded: filtersOpen) { filtersOpen.toggle() }
        }
        .overlay {
            BottomSheet(isPresented: $filtersOpen) {
                AnalyticsFiltersPane(model: activeModel, hide: { filtersOpen = false }, picker: $picker)
            }
        }
        .overlay {
            switch picker {
            case .goals:
                FGGoalPickerModal(variant: .filter, title: "Filter by Goal",
                                  options: GoalTree(rootId: model.rootId, goals: goalRecords, levels: app.goalLevels(rootId: model.rootId)).nodes.map { ($0.goal, $0.depth) },
                                  levels: app.goalLevels(rootId: model.rootId), initial: activeModel.filters.goalIds,
                                  searchPlaceholder: "Search goals",
                                  apply: { activeModel.filters.goalIds = $0 }, close: { picker = nil })
            case .activities:
                FGActivityPickerModal(activities: activeModel.activities, groups: activeModel.groups, initial: activeModel.filters.activityIds,
                                      apply: { activeModel.filters.activityIds = $0.sorted() }, close: { picker = nil })
            case .tags, nil:
                EmptyView()
            }
        }
        .fgModal(isPresented: $savedOpen) { SavedAnalyticsSheet(model: model) }
        .fgModal(isPresented: $consoleOpen) { AnalyticsQueryConsoleSheet(model: model) }
        .fgModal(isPresented: $settingGoal) { AnalyticsSetGoalSheet(model: activeModel, app: app) }
        .fgModal(isPresented: $annotationsOpen) { AnalyticsAnnotationsSheet(annotations: $annotations) }
        .alert("Save view", isPresented: $naming) {
            TextField("View name", text: $name)
            Button("Save") { run { try await model.save(as: name); Haptics.add() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Name this analytics view.") }
    }

    /// The fractal's goals as records, for the goal filter's tree.
    private var goalRecords: [JSONValue] { model.allGoalRows.map { row in
        var object = row.object ?? [:]
        object["attributes"] = ["parent_id": row["parent_id"] ?? .null, "type": row["type"] ?? .null]
        return .object(object)
    } }

    private enum AnalyticsWeb {
        static let headerGap: CGFloat = 8 // web: client/src/components/analytics/AnalyticsTopBar.module.css .topBar
        static let titleSize: CGFloat = 18 // web: client/src/components/analytics/AnalyticsTopBar.module.css .viewTitle
        static let titleHeight: CGFloat = 22 // web: client/src/components/analytics/AnalyticsTopBar.module.css .viewTitle
        static let windowControlWidth: CGFloat = 34 // web: client/src/components/analytics/ProfileWindow.module.css .headerBtn
        static let windowControlHeight: CGFloat = 44 // web: client/src/components/analytics/ProfileWindow.module.css .headerBtn
        static let closeControlWidth: CGFloat = 44 // web: client/src/components/analytics/ProfileWindow.module.css .closeBtn
        static let cardHeight: CGFloat = 112 // web: client/src/components/analytics/ProfileWindow.module.css .categoryCard
        static let cardGap: CGFloat = 16 // web: client/src/components/analytics/ProfileWindow.module.css .categoryCard
        static let cardPadding: CGFloat = 16 // web: client/src/components/analytics/ProfileWindow.module.css .categoryCard
        static let minimizedInset: CGFloat = 8 // web: client/src/components/analytics/ProfileWindow.module.css .minimizedHeaderOverlay
        static let minimizedGap: CGFloat = 6 // web: client/src/components/analytics/ProfileWindow.module.css .minimizedHeaderOverlay
        static let hairline: CGFloat = 1 // web: client/src/components/analytics/ProfileWindow.module.css .minimizedHeaderButton
        static let minimizedSide: CGFloat = 34 // web: client/src/components/analytics/ProfileWindow.module.css .minimizedHeaderButton
        static let minimizedFill: Double = 0.58 // web: client/src/components/analytics/ProfileWindow.module.css .minimizedHeaderButton (bg-surface 58%)
        static let minimizedEdge: Double = 0.7 // web: client/src/components/analytics/ProfileWindow.module.css .minimizedHeaderButton (border 70%)
        static let windowIcon: CGFloat = 14 // web: client/src/components/analytics/ProfileWindow.jsx header icons
        static let minimizedIcon: CGFloat = 15 // web: client/src/components/analytics/ProfileWindow.jsx RestoreHeaderIcon size
        static let minimizedDisabledOpacity: Double = 0.36 // web: client/src/components/analytics/ProfileWindow.module.css .minimizedHeaderButton:disabled
        static let maxWindows = 4 // web: client/src/pages/Analytics.jsx MAX_WINDOWS
        static let windowInsetH: CGFloat = 21 // web: client/src/pages/Analytics.module.css .gridSurface + ProfileWindow padding
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: AnalyticsWeb.headerGap) {
            Text(model.viewName)
                .font(Metric.font(size: AnalyticsWeb.titleSize, weight: .bold))
                .foregroundStyle(Palette.textPrimary)
                .frame(maxWidth: .infinity, minHeight: AnalyticsWeb.titleHeight, alignment: .leading)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: Metric.spacing("sm")) {
                Spacer(minLength: 0)
                if model.hasUnsavedChanges && model.visualization != nil {
                    HeaderButton(title: "Save", variant: .primary) {
                        if model.viewId == nil { name = ""; naming = true } else { run { try await model.save(); Haptics.add() } }
                    }
                }
                HeaderButton(title: "Saved Analytics") { savedOpen = true }
                if model.showsQueryConsole {
                    HeaderButton(title: "Query Console") { consoleOpen = true }
                }
            }
            if let failure { Text(failure).font(Metric.font("sm")).foregroundStyle(Palette.danger) }
        }
        .padding(.horizontal, Metric.spacing("md")).padding(.vertical, Metric.spacing("sm"))
        .background(Palette.appBackground)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    // MARK: The window (ProfileWindow)

    private func window(for pane: AnalyticsModel, paneIndex: Int, removable: Bool) -> some View {
        let isFocused = activePaneIndex == paneIndex
        let minimized = minimizedPanes.contains(ObjectIdentifier(pane))
        let close = {
            guard removable else { return }
            let idx = paneIndex - 1
            if idx >= 0 && idx < extraPanes.count { extraPanes.remove(at: idx) }
            if activePaneIndex >= paneIndex { activePaneIndex = max(0, activePaneIndex - 1) }
        }
        return VStack(alignment: .leading, spacing: 0) {
            if !minimized {
            VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                HStack(spacing: Metric.spacing("xs")) {
                    if pane.category != nil {
                        iconButton("house", label: "Analytics home") { pane.choose(category: nil) }
                        iconButton("arrow.left", label: "Back") {
                            if pane.visualization != nil { pane.choose(visualization: nil) } else { pane.choose(category: nil) }
                        }
                    }
                    Spacer()
                    if pane.visualization != nil {
                        iconButton("note.text", label: "Annotations") { activePaneIndex = paneIndex; annotationsOpen = true }
                        iconButton("target", label: "Set goal from chart") { activePaneIndex = paneIndex; settingGoal = true }
                    }
                    if extraPanes.count > 0 {
                        Button(isFocused ? "Filtering this" : "Filter") {
                            activePaneIndex = paneIndex
                            filtersOpen = true
                        }
                        .font(Metric.font("2xs", weight: .semibold))
                        .foregroundStyle(isFocused ? Palette.brand : Palette.textSecondary)
                        .buttonStyle(.plain)
                    }
                    // canSplit: only while there's room for another window. The web's menu splits side by side
                    // ("Split Vertical") or one above the other ("Split Horizontal"); windows on a phone stack, so
                    // only the latter is offered.
                    if 1 + extraPanes.count < AnalyticsWeb.maxWindows {
                        iconButton("rectangle.split.1x2", label: "Split panel", width: AnalyticsWeb.windowControlWidth) {
                            splitMenuPane = ObjectIdentifier(pane)
                        }
                        .fgDropdown(isPresented: Binding(get: { splitMenuPane == ObjectIdentifier(pane) },
                                                         set: { if !$0 { splitMenuPane = nil } }),
                                    hug: true, align: .right) {
                            FGDropdownMenu {
                                FGDropdownMenuItem("Split Horizontal", first: true) {
                                    splitMenuPane = nil
                                    extraPanes.append(AnalyticsModel(app: app, rootId: model.rootId))
                                    activePaneIndex = extraPanes.count
                                }
                            }
                        }
                    }
                    iconButton("chevron.up", label: "Minimize analytics panel header", width: AnalyticsWeb.windowControlWidth) {
                        minimizedPanes.insert(ObjectIdentifier(pane))
                    }
                    iconButton("xmark", label: "Close analytics window", width: AnalyticsWeb.closeControlWidth, action: close)
                        .disabled(!removable)
                }
                HStack(spacing: 10) {
                    Image(systemName: titleIcon(for: pane)).font(.system(size: 15)).foregroundStyle(Palette.textPrimary)
                    Text(pane.current?.name ?? AnalyticsModel.categories.first { $0.id == pane.category }?.name ?? "Analytics")
                        .font(Metric.font(size: 17, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                }
            }
            .padding(14)
            Rectangle().fill(Palette.border).frame(height: 1)
            }
            VStack(alignment: .leading, spacing: 14) {
                if pane.category == nil {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: Metric.spacing("md")), GridItem(.flexible(), spacing: Metric.spacing("md"))], spacing: Metric.spacing("md")) {
                        ForEach(AnalyticsModel.categories, id: \.id) { category in
                            choiceCard(category.name, icon: Self.categoryIcons[category.id] ?? "chart.bar") {
                                activePaneIndex = paneIndex
                                pane.choose(category: category.id)
                            }
                        }
                    }
                } else if let current = pane.current {
                    AnalyticsChart(model: pane, visualization: current)
                    if !annotations.isEmpty {
                        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                            Text("ANNOTATIONS").font(Metric.font(size: 10, weight: .bold)).foregroundStyle(Palette.textMuted)
                            ForEach(Array(annotations.enumerated()), id: \.offset) { _, ann in
                                Text("\(ann.date): \(ann.text)").font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                            }
                        }
                        .padding(Metric.spacing("sm")).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: 6))
                    }
                } else {
                    ForEach(pane.visualizations, id: \.id) { visualization in
                        choiceCard(visualization.name, icon: Self.icons[visualization.id] ?? "chart.bar") {
                            activePaneIndex = paneIndex
                            pane.choose(visualization: visualization.id)
                        }
                    }
                }
            }
            .padding(Metric.spacing("lg"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.appBackground.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .topTrailing) {
            // renderMinimizedHeaderOverlay: restore and close, over the window's corner.
            if minimized {
                HStack(spacing: AnalyticsWeb.minimizedGap) {
                    iconButton("chevron.down", label: "Restore analytics panel header", minimized: true) {
                        minimizedPanes.remove(ObjectIdentifier(pane))
                    }
                    iconButton("xmark", label: "Close analytics window", minimized: true, action: close)
                        .disabled(!removable)
                        .opacity(removable ? 1 : AnalyticsWeb.minimizedDisabledOpacity)
                }
                .padding(AnalyticsWeb.minimizedInset)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isFocused ? Palette.brand : Palette.border, lineWidth: isFocused ? 1.5 : 1))
        .onTapGesture { activePaneIndex = paneIndex }
    }

    private func titleIcon(for pane: AnalyticsModel) -> String {
        if let v = pane.visualization, let icon = Self.icons[v] { return icon }
        if let c = pane.category, let icon = Self.categoryIcons[c] { return icon }
        return "chart.xyaxis.line"
    }

    static let categoryIcons = ["goals": "circle.fill", "sessions": "stopwatch", "activities": "bolt.fill"]
    static let icons = [
        "stats": "chart.bar", "completionTimeline": "chart.line.uptrend.xyaxis", "timeDistribution": "chart.bar.xaxis",
        "completionRateByLevel": "percent", "goalAging": "hourglass", "goalMomentum": "flame", "staleGoals": "moon.zzz",
        "sessionTrends": "chart.bar.fill", "sectionPie": "chart.pie", "streaks": "waveform.path.ecg", "startDistribution": "clock",
        "durationHistogram": "chart.bar.doc.horizontal", "scatterPlot": "chart.dots.scatter", "activityTrends": "chart.bar.fill",
        "metricTrends": "chart.xyaxis.line", "metricProgress": "arrow.up.right", "groupMix": "square.grid.2x2",
    ]

    private var titleIcon: String {
        if let id = model.visualization { return Self.icons[id] ?? "chart.bar" }
        return model.category.flatMap { Self.categoryIcons[$0] } ?? "chart.bar"
    }

    /// A window control (.headerBtn), or one of the minimized window's (.minimizedHeaderButton: 34pt, muted, on a
    /// translucent surface).
    private func iconButton(_ name: String, label: String, width: CGFloat = 36, minimized: Bool = false,
                            action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metric.radius("md"))
        return Button(action: action) {
            Image(systemName: name).font(.system(size: minimized ? AnalyticsWeb.minimizedIcon : AnalyticsWeb.windowIcon))
                .foregroundStyle(minimized ? Palette.textMuted : Palette.textSecondary)
                .frame(width: minimized ? AnalyticsWeb.minimizedSide : width,
                       height: minimized ? AnalyticsWeb.minimizedSide : AnalyticsWeb.windowControlHeight)
                .background(minimized ? AnyShapeStyle(ThemeColor("color-bg-surface").opacity(AnalyticsWeb.minimizedFill)) : AnyShapeStyle(Color.clear), in: shape)
                .overlay(shape.strokeBorder(Palette.border.opacity(minimized ? AnalyticsWeb.minimizedEdge : 1), lineWidth: AnalyticsWeb.hairline))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func choiceCard(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: AnalyticsWeb.cardGap) {
                Image(systemName: icon).font(.system(size: 15)).foregroundStyle(Palette.textSecondary).frame(width: 40, height: 40)
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
                Text(title).font(Metric.font("lg", weight: .medium)).foregroundStyle(Palette.textPrimary)
            }
            .padding(AnalyticsWeb.cardPadding)
            .frame(maxWidth: .infinity, minHeight: AnalyticsWeb.cardHeight, alignment: .topLeading)
            .background(Palette.card.opacity(0.7), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The card reads as its title; the symbol above it is decorative.
        .accessibilityLabel(title)
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task { do { failure = nil; try await action() } catch { failure = OnlineAction.message(error) } }
    }
}

/// One chart and its controls (visualizations/*/index.jsx).
struct AnalyticsChart: View {
    let model: AnalyticsModel
    let visualization: AnalyticsModel.Visualization
    @Environment(\.colorScheme) private var scheme

    private var sessions: [JSONValue] { model.scopedEvidence.sessions }
    private var goals: [JSONValue] { model.goalRows }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let notice = model.goals.staleNotice ?? (model.evidenceStale ? "Showing what this phone kept. Connect to refresh." : nil) {
                Text(notice).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            }
            if visualization.needsActivity || ["activityTrends"].contains(visualization.id) { activityPicker }
            chart
        }
    }

    @ViewBuilder private var chart: some View {
        switch (model.category ?? "", visualization.id) {
        case ("goals", "stats"): goalStats
        case ("goals", "completionTimeline"): completionTimeline
        case ("goals", "timeDistribution"): timeDistribution
        case ("goals", "completionRateByLevel"):
            bars(AnalyticsCharts.completionRate(goals), unit: "%", empty: "Completion rates appear once goals exist in this scope.")
        case ("goals", "goalAging"):
            bars(AnalyticsCharts.aging(goals), unit: nil, empty: "Goal ages appear once there are active goals in this scope.")
        case ("goals", "goalMomentum"):
            bars(AnalyticsCharts.momentum(goals), unit: "h", horizontal: true, empty: "Momentum appears once activities linked to goals track time.")
        case ("goals", "staleGoals"): staleGoals
        case ("sessions", "stats"): sessionStats
        case ("sessions", "sessionTrends"): sessionTrends
        case ("sessions", "sectionPie"): sectionTime
        case ("sessions", "streaks"): streaks
        case ("sessions", "startDistribution"): startDistribution
        case ("sessions", "durationHistogram"): durationHistogram
        case ("activities", "groupMix"):
            bars(AnalyticsCharts.groupMix(activities: model.activities, groups: model.groups, instances: model.scopedEvidence.instances), unit: nil,
                 empty: "The group mix appears once activities have been done in this scope.")
        case ("activities", "activityTrends"): activityTrends
        case ("activities", "metricProgress"): metricProgress
        default: activityChart
        }
    }

    private func binding(_ key: String, _ fallback: String) -> Binding<String> {
        Binding(get: { model.state[key]?.string ?? fallback }, set: { model.state[key] = .string($0) })
    }

    private var activityPicker: some View {
        SettingsSelect(options: (visualization.needsActivity ? [] : [("", "All activities")])
                       + model.activities.compactMap { activity in activity["id"]?.string.map { ($0, activity["name"]?.string ?? "") } },
                       value: Binding(get: { model.activityId ?? "" }, set: { model.activityId = $0.isEmpty ? nil : $0 }), size: .compact)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(Metric.font("xl", weight: .semibold)).foregroundStyle(Palette.textSecondary)
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(Metric.font("sm")).foregroundStyle(Palette.textMuted).frame(maxWidth: .infinity).padding(Metric.spacing("xl"))
    }

    // MARK: Stat cards (StatCard)

    private func statGrid(_ cards: [(value: String, label: String, sub: String, color: String)]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(cards, id: \.label) { card in
                HStack(spacing: 10) {
                    Text(card.value).font(Metric.font(size: 26, weight: .bold)).foregroundStyle(Color(hex: card.color))
                        .minimumScaleFactor(0.6).lineLimit(2)
                    VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                        Text(card.label.uppercased()).font(Metric.font("xs", weight: .medium)).foregroundStyle(Palette.textSecondary)
                        Text(card.sub).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    }
                }
                .padding(Metric.spacing("md"))
                .frame(maxWidth: .infinity, minHeight: 90, alignment: .leading)
                .background(Palette.card.opacity(0.8), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
            }
        }
    }

    private var goalStats: some View {
        let summary = model.goalSummary
        return VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            heading("Goal Summary")
            statGrid([
                ("\(Int(summary["completed_goals"]?.number ?? 0))", "Completed", String(format: "%.1f%% rate", summary["completion_rate"]?.number ?? 0), "#4caf50"),
                ("\(Prescription.format(summary["avg_goal_age_days"]?.number ?? 0, precision: 1))d", "Avg Age", "Days old", "#2196f3"),
                ("\(Prescription.format(summary["avg_time_to_completion_days"]?.number ?? 0, precision: 1))d", "Avg to Complete", "Days", "#ff9800"),
                (AnalyticsCharts.duration(summary["avg_duration_to_completion_seconds"]?.number ?? 0), "Avg Time", "Per goal", "#9c27b0"),
            ])
        }
    }

    private var sessionStats: some View {
        let stats = AnalyticsCharts.sessionStats(sessions)
        return VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            heading("Session Summary")
            statGrid([
                ("\(stats.total)", "Total Sessions", "Selected range", "#2196f3"),
                ("\(stats.completed)", "Completed", "\(stats.rate)% rate", "#4caf50"),
                (AnalyticsCharts.duration(stats.seconds), "Total Time", "Practiced", "#ff9800"),
                (AnalyticsCharts.duration(stats.average), "Avg Duration", "Per session", "#9c27b0"),
            ])
        }
    }

    // MARK: Bars

    private func bars(_ rows: [AnalyticsCharts.Bar], unit: String?, horizontal: Bool = false, empty text: String) -> some View {
        Group {
            if rows.isEmpty || rows.allSatisfy({ $0.value == 0 }) {
                empty(text)
            } else if horizontal {
                Chart(rows) { row in
                    BarMark(x: .value("Value", row.value), y: .value("Label", row.label)).foregroundStyle(Palette.brand.color(dark: scheme == .dark))
                        .annotation(position: .trailing) { Text(row.detail ?? "").font(Metric.font(size: 10)).foregroundStyle(Palette.textMuted) }
                }
                .frame(height: CGFloat(max(160, rows.count * 32)))
            } else {
                Chart(rows) { row in
                    BarMark(x: .value("Label", row.label), y: .value("Value", row.value)).foregroundStyle(Palette.brand.color(dark: scheme == .dark))
                        .annotation(position: .top) {
                            Text(row.detail ?? "\(Prescription.format(row.value, precision: 1))\(unit ?? "")").font(Metric.font(size: 10))
                                .foregroundStyle(Palette.textMuted)
                        }
                }
                .frame(height: 220)
            }
        }
    }

    private func bucketChart(_ result: (grain: String, rows: [ChartGrain.Row]), byTime: Bool, label: String) -> some View {
        Group {
            if result.rows.isEmpty {
                empty("\(label) appear once there's history in this scope.")
            } else {
                Chart(result.rows, id: \.key) { row in
                    BarMark(x: .value("Date", ChartGrain.dateFor(row.key), unit: result.grain == "month" ? .month : result.grain == "week" ? .weekOfYear : .day),
                            y: .value(label, byTime ? row.seconds / 3600 : Double(row.count)))
                        .foregroundStyle(Palette.brand.color(dark: scheme == .dark))
                }
                .chartYAxisLabel(byTime ? "Hours" : label)
                .frame(height: 220)
            }
        }
    }

    private func groupNames(_ groupBy: String) -> [String: String] {
        if groupBy == "template" {
            return Dictionary(model.templates.compactMap { t in t["id"]?.string.map { ($0, t["name"]?.string ?? "Template") } },
                              uniquingKeysWith: { first, _ in first })
        }
        return Dictionary(model.programDayChoices.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    private func groupedChart(_ result: (grain: String, rows: [AnalyticsCharts.GroupedRow]), byTime: Bool) -> some View {
        Group {
            if result.rows.isEmpty {
                empty("Sessions appear once there's history in this scope.")
            } else {
                Chart(result.rows) { row in
                    BarMark(x: .value("Date", ChartGrain.dateFor(row.key), unit: result.grain == "month" ? .month : result.grain == "week" ? .weekOfYear : .day),
                            y: .value("Sessions", byTime ? row.seconds / 3600 : Double(row.count)))
                        .foregroundStyle(by: .value("Group", row.group))
                }
                .chartYAxisLabel(byTime ? "Hours" : "Sessions")
                .frame(height: 240)
            }
        }
    }

    private var sessionTrends: some View {
        let measure = model.state["measure"]?.string ?? "sessions"
        return VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            if let groupBy = model.state["groupBy"]?.string, groupBy == "template" || groupBy == "programDay" {
                groupedChart(AnalyticsCharts.groupedSessionTrends(sessions, groupBy: groupBy, grain: model.state["grain"]?.string,
                                                                  timeZone: model.timeZone, names: groupNames(groupBy)),
                             byTime: measure == "duration")
            } else {
                bucketChart(AnalyticsCharts.sessionTrends(sessions, grain: model.state["grain"]?.string, timeZone: model.timeZone),
                            byTime: measure == "duration", label: "Sessions")
            }
        }
    }

    private var activityTrends: some View {
        let measure = model.state["measure"]?.string ?? "count"
        return VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            bucketChart(AnalyticsCharts.activityTrends(model.scopedEvidence.instances, activityId: model.activityId,
                                                       grain: model.state["grain"]?.string, timeZone: model.timeZone),
                        byTime: measure == "duration", label: "Activities")
        }
    }

    private var sectionTime: some View {
        let rows = AnalyticsCharts.sectionTime(sessions, instances: model.scopedEvidence.instances)
        return VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            if rows.isEmpty {
                empty("Section time appears after activities have tracked time inside session sections.")
            } else {
                Chart(rows) { row in
                    SectorMark(angle: .value("Time", row.value), innerRadius: .ratio(0.5)).foregroundStyle(by: .value("Section", row.label))
                }
                .frame(height: 220)
                ForEach(rows) { row in
                    HStack { Text(row.label); Spacer(); Text(row.detail ?? "") }.font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                }
            }
        }
    }

    private var streaks: some View {
        let today = ChartGrain.dayKey(Date(), timeZone: model.timeZone)
        let result = AnalyticsCharts.streaks(sessions, today: today, timeZone: model.timeZone)
        return VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            statGrid([
                ("\(result.current)", "Current Streak", "days", result.current > 0 ? "#ff9800" : "#9e9e9e"),
                ("\(result.longest)", "Longest Streak", "days", "#4caf50"),
                ("\(result.activeDays)", "Active Days", "with a session", "#2196f3"),
            ])
            if result.current > 0 {
                Text(result.current >= result.longest ? "You're on a \(result.current)-day streak. That's your best yet!"
                     : "You're on a \(result.current)-day streak. Keep going to beat your record of \(result.longest) days!")
                    .font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
            }
            if !result.runs.isEmpty {
                Chart(Array(result.runs.enumerated()), id: \.offset) { _, run in
                    BarMark(xStart: .value("Start", ChartGrain.dateFor(run.start)), xEnd: .value("End", ChartGrain.dateFor(run.end).addingTimeInterval(86_400)),
                            y: .value("Streak", "Streaks"))
                        .foregroundStyle(run.length == result.longest ? Color(hex: "#4caf50") : Palette.brand.color(dark: scheme == .dark))
                }
                .frame(height: 70)
            }
        }
    }

    private var startDistribution: some View {
        let markers = model.state["markers"]?.array?.compactMap(\.string) ?? ["start"]
        let series = markers.map { marker in (marker == "end" ? "Session End" : "Session Start", AnalyticsCharts.hours(sessions, field: marker, timeZone: model.timeZone)) }
        return VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            Chart {
                ForEach(series, id: \.0) { name, counts in
                    ForEach(Array(counts.enumerated()), id: \.offset) { hour, count in
                        BarMark(x: .value("Hour", hour), y: .value("Sessions", count)).foregroundStyle(by: .value("Marker", name))
                            .position(by: .value("Marker", name))
                    }
                }
            }
            .chartXScale(domain: 0...23)
            .frame(height: 220)
        }
    }

    private var durationHistogram: some View {
        let count = Int(model.state["bucketCount"]?.number ?? 5)
        return VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            bars(AnalyticsCharts.durationHistogram(sessions, count: count), unit: nil, empty: "Session lengths appear once sessions are recorded.")
        }
    }

    private var completionTimeline: some View {
        let points = AnalyticsCharts.completions(goals, timeZone: model.timeZone)
        return Group {
            if points.isEmpty {
                empty("The timeline appears once goals are completed.")
            } else {
                Chart(points, id: \.day) { point in
                    AreaMark(x: .value("Date", ChartGrain.dateFor(point.day)), y: .value("Completed", point.total))
                        .foregroundStyle(Color(hex: "#4caf50").opacity(0.25)).interpolationMethod(.stepEnd)
                    LineMark(x: .value("Date", ChartGrain.dateFor(point.day)), y: .value("Completed", point.total))
                        .foregroundStyle(Color(hex: "#4caf50")).interpolationMethod(.stepEnd)
                }
                .chartYAxisLabel("Goals completed")
                .frame(height: 220)
            }
        }
    }

    /// GoalTimeDistribution: each goal's time per bucket, stacked, from the server's roll-up.
    private var timeDistribution: some View {
        let rollup = model.rollup.value?["time_rollup"]
        let series = rollup?["series"]?.array ?? []
        let marks = Self.rollupMarks(series)
        let grain = rollup?["grain"]?.string ?? "week"
        return Group {
            if marks.isEmpty {
                empty("Time per goal appears once activities linked to goals track time.")
            } else {
                Chart(Array(marks.enumerated()), id: \.offset) { _, mark in
                    BarMark(x: .value("Date", mark.date, unit: grain == "month" ? .month : grain == "week" ? .weekOfYear : .day),
                            y: .value("Hours", mark.hours))
                        .foregroundStyle(by: .value("Goal", mark.name))
                }
                .chartYAxisLabel("Hours")
                .frame(height: 260)
            }
        }
        .task { if model.rollup.value == nil { await model.rollup.load() } }
    }

    struct RollupMark {
        let name: String
        let date: Date
        let hours: Double
    }

    static func rollupMarks(_ series: [JSONValue]) -> [RollupMark] {
        var marks: [RollupMark] = []
        for line in series {
            var name = line["name"]?.string ?? ""
            if line["remainder"]?.bool == true { name += " · other" }
            for bucket in line["buckets"]?.array ?? [] {
                let seconds = bucket["duration_seconds"]?.number ?? 0
                marks.append(RollupMark(name: name, date: ChartGrain.dateFor(bucket["date"]?.string ?? ""), hours: seconds / 3600))
            }
        }
        return marks
    }

    private func staleRow(_ row: AnalyticsCharts.StaleGoal) -> some View {
        let level = row.goal["level_name"]?.string ?? row.goal["type"]?.string ?? ""
        let last = row.last.map { " · last activity " + $0.formatted(.dateTime.month(.abbreviated).day().year()) } ?? ""
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(row.goal["name"]?.string ?? "").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                Spacer()
                Text("\(row.days)d").font(Metric.font("sm", weight: .bold)).foregroundStyle(Palette.warning)
            }
            Text(level + last).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
        }
        .padding(10)
        .background(Palette.card.opacity(0.8), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
    }

    private var staleGoals: some View {
        let rows = AnalyticsCharts.stale(goals)
        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            if rows.isEmpty {
                empty("No stale goals: every active goal has had activity in the last two weeks.")
            }
            ForEach(rows, id: \.goal) { row in staleRow(row) }
        }
    }

    // MARK: Activity charts

    private var selectedActivity: JSONValue? { model.activities.first { $0["id"]?.string == model.activityId } }

    private var metricProgress: some View {
        let metrics = selectedActivity?["metric_definitions"]?.array ?? []
        let metricId = model.state["metric"]?.string ?? metrics.first { $0["track_progress"]?.bool != false }?["id"]?.string
        let rows = AnalyticsCharts.metricProgress(model.scopedEvidence.instances[model.activityId ?? ""] ?? [], metricId: metricId)
        return VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            if model.activityId == nil {
                empty("Choose an activity to see its progress.")
            } else {
                if rows.isEmpty {
                    empty("Metric progress appears once two included activity instances can be compared.")
                } else {
                    Chart(rows) { row in
                        BarMark(x: .value("Session", row.at, unit: .day), y: .value("Change %", row.value))
                            .foregroundStyle(row.improved ? Color(hex: "#22c55e") : row.regressed ? Color(hex: "#ef4444") : Color(hex: "#94a3b8"))
                    }
                    .chartYAxisLabel("% change")
                    .frame(height: 220)
                }
            }
        }
    }

    @ViewBuilder private var activityChart: some View {
        if model.activityId == nil {
            empty("Choose an activity to chart.")
        } else {
            let chart = model.savedChart
            if chart.drawsNatively {
                SavedViewChartView(evidence: model.activityEvidence, conditions: model.goalConditions, levels: model.levels,
                                   view: chart, height: 240).id(model.activityId)
            } else {
                empty("Choose an activity with metrics to chart.")
            }
        }
    }
}

extension ChartGrain {
    /// A "YYYY-MM-DD" bucket as a date at the start of that day.
    static func dateFor(_ key: String) -> Date {
        let parts = key.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return Date(timeIntervalSince1970: 0) }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) ?? Date(timeIntervalSince1970: 0)
    }

    static func dayKey(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

/// AnalyticsViewsModal: the saved views, searchable; open, duplicate or delete one; start a new view.
/// @web analytics/AnalyticsViewsModal
struct SavedAnalyticsSheet: View {
    let model: AnalyticsModel
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var filterId = "all"
    @State private var previewId: String?
    @State private var showingPreview = false
    @State private var deleting: JSONValue?
    @State private var attaching: JSONValue?
    @State private var error: String?
    @Environment(AppModel.self) private var app

    /// SavedAnalyticsModal.module.css layout metrics.
    private enum Web {
        static let filtersTop: CGFloat = 14
        static let inputHeight: CGFloat = 38
        static let segmentPadding: CGFloat = 4
        static let segmentPadH: CGFloat = 10 // web: client/src/components/analytics/SavedAnalyticsModal.module.css .segment
        static let segmentHeight: CGFloat = 30
        static let listGap: CGFloat = 7
        static let rowMinHeight: CGFloat = 52
        static let rowVerticalPadding: CGFloat = 15 // web: client/src/components/analytics/SavedAnalyticsModal.module.css .row
    }

    private static let filters: [(id: String, label: String)] = [
        ("all", "All"), ("views", "Views"), ("dashboards", "Dashboards"), ("goals", "On goals"), ("pinned", "Pinned"),
    ]

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        let views = model.views.filter { view in
            let isView = (view["kind"]?.string ?? "view") == "view"
            let matchesFilter = switch filterId {
            case "views": isView
            case "dashboards": !isView
            case "goals": !(view["goals"]?.array ?? []).isEmpty
            case "pinned": view["pinned"]?.bool == true
            default: true
            }
            return matchesFilter && (query.isEmpty || (view["name"]?.string ?? "").lowercased().contains(query))
        }
        let dashboards = model.views.filter { ($0["kind"]?.string ?? "view") != "view" }.count
        let viewCount = model.views.count - dashboards
        let selectedPreview = views.first { $0["id"]?.string == previewId } ?? views.first

        WebModal(title: "Saved Analytics", error: error) {
            if showingPreview, let item = selectedPreview {
                previewDetail(item)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: Metric.spacing("md")) {
                        Text("\(model.views.count) saved · \(viewCount) view\(viewCount == 1 ? "" : "s") · \(dashboards) dashboard\(dashboards == 1 ? "" : "s")")
                            .font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                        Spacer(minLength: 0)
                        Button("New view") { model.startNew(); dismiss() }.buttonStyle(.fg(.primary, size: .sm))
                    }
                    VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                        WebTextField(placeholder: "Search names, charts or goals", text: $search)
                            .accessibilityLabel("Search saved analytics")
                            .frame(minHeight: Web.inputHeight)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Metric.spacing("2xs")) {
                                ForEach(Self.filters, id: \.id) { filter in
                                    let active = filterId == filter.id
                                    Button { filterId = filter.id } label: {
                                        Text(filter.label)
                                            .font(Metric.font("xs", weight: active ? .semibold : .regular))
                                            .foregroundStyle(active ? Palette.textPrimary : Palette.textSecondary)
                                            .padding(.horizontal, Web.segmentPadH)
                                            .frame(minHeight: Web.segmentHeight)
                                            .background(active ? AnyShapeStyle(Palette.card) : AnyShapeStyle(.clear),
                                                        in: RoundedRectangle(cornerRadius: Metric.radius("xs")))
                                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("xs"))
                                                .strokeBorder(active ? AnyShapeStyle(Palette.border) : AnyShapeStyle(.clear), lineWidth: 1))
                                    }
                                    .buttonStyle(BareButtonStyle())
                                }
                            }
                        }
                        .padding(Web.segmentPadding)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                    }
                    .padding(.top, Web.filtersTop).padding(.bottom, Metric.spacing("md"))

                    if views.isEmpty {
                        Text(model.views.isEmpty ? "No saved analytics yet. Build a chart and press Save." : "Nothing saved matches.")
                            .font(Metric.font("sm")).foregroundStyle(Palette.textMuted).padding(Metric.spacing("lg"))
                    } else {
                        VStack(spacing: Web.listGap) {
                            ForEach(views, id: \.self) { view in row(view, selected: selectedPreview?["id"]?.string == view["id"]?.string) }
                        }
                        .padding(.bottom, Web.listGap)
                    }
                }
            }
        }
        .alert("Delete view", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { view in
            Button("Delete", role: .destructive) { run { try await model.delete(view: view); Haptics.destructive(); showingPreview = false } }
            Button("Cancel", role: .cancel) {}
        } message: { view in Text("Delete \"\(view["name"]?.string ?? "")\"? Goals showing it lose the chart.") }
        .fgModal(isPresented: Binding(get: { attaching != nil }, set: { if !$0 { attaching = nil } })) {
            if let view = attaching {
                let goalRecords: [JSONValue] = model.allGoalRows.map { row in
                    var object = row.object ?? [:]
                    object["attributes"] = ["parent_id": row["parent_id"] ?? .null, "type": row["type"] ?? .null]
                    return .object(object)
                }
                let options = GoalTree(rootId: model.rootId, goals: goalRecords, levels: app.goalLevels(rootId: model.rootId)).nodes.map { ($0.goal, $0.depth) }
                let initialIds = (view["goals"]?.array ?? []).compactMap { $0["id"]?.string }
                FGGoalPickerModal(
                    variant: .associate,
                    title: "Show \"\(view["name"]?.string ?? "")\" on goals",
                    options: options,
                    levels: app.goalLevels(rootId: model.rootId),
                    initial: initialIds,
                    searchPlaceholder: "Search goals",
                    showClear: false,
                    confirmLabel: "Save",
                    apply: { chosen in
                        guard let viewId = view["id"]?.string else { return }
                        run {
                            _ = try await OnlineAction.send(app, "PUT", "\(model.rootId)/dashboards/\(viewId)/goals",
                                                            body: ["goal_ids": .array(chosen.map(JSONValue.string))])
                            await app.syncNow()
                        }
                    },
                    close: { attaching = nil }
                )
            }
        }
    }

    private func row(_ view: JSONValue, selected: Bool) -> some View {
        let chart = SavedViewChart(layout: view["layout"])
        let category = AnalyticsModel.categories.first { $0.id == chart.category }?.name
        let name = chart.category.flatMap { AnalyticsModel.registry[$0] }?.first { $0.id == chart.visualization }?.name
        return HStack(alignment: .center, spacing: Metric.spacing("md")) {
            Button {
                previewId = view["id"]?.string
                showingPreview = true
            } label: {
                HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                    Image(systemName: AnalyticsView.icons[chart.visualization ?? ""] ?? "chart.bar")
                        .foregroundStyle(Palette.textSecondary)
                        .padding(.top, Metric.spacing("2xs"))
                    VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                        Text(view["name"]?.string ?? "")
                            .font(Metric.font("md", weight: .semibold)).lineHeight(14, 14 * 1.55)
                            .foregroundStyle(Palette.textPrimary).lineLimit(1)
                        Text([category, name].compactMap { $0 }.joined(separator: " · "))
                            .font(Metric.font("xs")).lineHeight(12, 12 * 1.55)
                            .foregroundStyle(Palette.textSecondary).lineLimit(1)
                        Text("Updated \(CatalogueFormat.lastUsed(view["updated_at"]?.string))")
                            .font(Metric.font("xs")).lineHeight(12, 12 * 1.55)
                            .foregroundStyle(Palette.textMuted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, Web.rowVerticalPadding).padding(.leading, Metric.spacing("md"))
                .frame(minHeight: Web.rowMinHeight, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(BareButtonStyle())
            Button("Open") { model.open(view: view); dismiss() }
                .buttonStyle(.fg(.secondary, size: .sm))
                .accessibilityLabel("Open \(view["name"]?.string ?? "")")
        }
        .padding(.trailing, Metric.spacing("md"))
        .background(selected ? AnyShapeStyle(ColorMix("color-brand-primary", 8, "color-bg-card")) : AnyShapeStyle(Palette.card),
                    in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(selected ? Palette.brand : Palette.border, lineWidth: 1))
    }

    private func previewDetail(_ view: JSONValue) -> some View {
        let chart = SavedViewChart(layout: view["layout"])
        let category = AnalyticsModel.categories.first { $0.id == chart.category }?.name
        let name = chart.category.flatMap { AnalyticsModel.registry[$0] }?.first { $0.id == chart.visualization }?.name
        return VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            Button("← Back") { showingPreview = false }
                .font(Metric.font("sm")).foregroundStyle(Palette.brand).buttonStyle(BareButtonStyle())
            Text(view["name"]?.string ?? "").font(Metric.font("base", weight: .semibold)).foregroundStyle(Palette.textPrimary)
            Text([category, name].compactMap { $0 }.joined(separator: " · ")).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            HStack(spacing: Metric.spacing("sm")) {
                Button("Edit goal associations") { attaching = view }.buttonStyle(.fg(.secondary, size: .sm))
                Button("Open") { model.open(view: view); dismiss() }.buttonStyle(.fg(.primary, size: .sm))
                Button("Duplicate") { run { try await model.duplicate(view: view); Haptics.add() } }.buttonStyle(.fg(.secondary, size: .sm))
                Spacer()
                Button("Delete", role: .destructive) { deleting = view }.buttonStyle(.fg(.danger, size: .sm))
            }
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task { do { error = nil; try await action() } catch { self.error = OnlineAction.message(error) } }
    }
}

/// Native Analytics Query Console: run preset or filtered queries against the fractal's local analytics data.
struct AnalyticsQueryConsoleSheet: View {
    let model: AnalyticsModel
    @State private var query = "sessions"
    @State private var search = ""

    var body: some View {
        WebModal(title: "Query Console") {
            VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                ToggleTabs(items: [("sessions", "Sessions"), ("goals", "Goals"), ("activities", "Activities")], value: $query)
                WebTextField(placeholder: "Filter results by name...", text: $search)
                let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let rows: [(title: String, detail: String)] = switch query {
                case "goals":
                    model.allGoalRows.compactMap { row in
                        let name = row["name"]?.string ?? "Goal"
                        guard q.isEmpty || name.lowercased().contains(q) else { return nil }
                        let done = row["completed"]?.bool == true ? "Completed" : "Open"
                        return (name, "\(row["type"]?.string ?? "") · \(done)")
                    }
                case "activities":
                    model.activities.compactMap { row in
                        let name = row["name"]?.string ?? "Activity"
                        guard q.isEmpty || name.lowercased().contains(q) else { return nil }
                        let metrics = (row["metric_definitions"]?.array ?? []).compactMap { $0["name"]?.string }.joined(separator: ", ")
                        return (name, metrics.isEmpty ? "No metrics" : metrics)
                    }
                default:
                    model.scopedEvidence.sessions.compactMap { row in
                        let name = row["name"]?.string ?? row["template_name"]?.string ?? "Session"
                        guard q.isEmpty || name.lowercased().contains(q) else { return nil }
                        let dur = Int((row["total_duration_seconds"]?.number ?? 0) / 60)
                        return (name, "\(String((row["session_start"]?.string ?? "").prefix(10))) · \(dur) min")
                    }
                }
                Text("\(rows.count) row\(rows.count == 1 ? "" : "s")").font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textMuted)
                VStack(spacing: 6) {
                    ForEach(Array(rows.prefix(50).enumerated()), id: \.offset) { _, row in
                        HStack {
                            Text(row.title).font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                            Spacer()
                            Text(row.detail).font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                        }
                        .padding(Metric.spacing("sm"))
                        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    }
                }
            }
        }
    }
}

/// Set a goal directly from an Analytics chart.
struct AnalyticsSetGoalSheet: View {
    let model: AnalyticsModel
    let app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var deadline = ""
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        WebModal(title: "Set Goal from Chart", primary: saving ? "Creating..." : "Create Goal",
                 primaryDisabled: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                 working: saving, error: error, primaryAction: {
                     let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                     guard !trimmed.isEmpty else { return }
                     saving = true; error = nil
                     Task {
                         do {
                             var body: [String: JSONValue] = ["name": .string(trimmed), "parent_id": .string(model.rootId)]
                             if !deadline.isEmpty { body["deadline"] = .string(deadline) }
                             _ = try await OnlineAction.send(app, "POST", "\(model.rootId)/goals", body: .object(body))
                             Haptics.add()
                             await app.syncNow()
                             dismiss()
                         } catch {
                             self.error = OnlineAction.message(error)
                         }
                         saving = false
                     }
                 }) {
            VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                FormField(label: "Goal name", text: $name, placeholder: model.current?.name ?? "New goal")
                VStack(alignment: .leading, spacing: 6) {
                    Text("Deadline").font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textPrimary)
                    DateField(day: $deadline)
                }
            }
        }
        .onAppear { name = model.current?.name ?? "" }
    }
}

/// Chart annotations modal: add or remove date-stamped notes on the active chart.
struct AnalyticsAnnotationsSheet: View {
    @Binding var annotations: [(date: String, text: String)]
    @State private var date = ""
    @State private var text = ""

    var body: some View {
        WebModal(title: "Chart Annotations") {
            VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                HStack(spacing: Metric.spacing("sm")) {
                    DateField(day: $date)
                    WebTextField(placeholder: "Annotation note...", text: $text)
                }
                Button("Add Annotation") {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    annotations.append((date: date.isEmpty ? "Note" : date, text: trimmed))
                    Haptics.add()
                    text = ""
                }
                .buttonStyle(SmallButtonStyle(variant: .primary))
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                ForEach(Array(annotations.enumerated()), id: \.offset) { idx, ann in
                    HStack {
                        Text("\(ann.date): \(ann.text)").font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                        Spacer()
                        Button { annotations.remove(at: idx); Haptics.remove() } label: {
                            Image(systemName: "trash").font(.system(size: 12)).foregroundStyle(Palette.danger)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(Metric.spacing("sm"))
                    .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                }
            }
        }
    }
}
