import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// AnalyticsFiltersSidebar / AnalyticsScopePane at phone width, in the bottom sheet "Show Sidebar" opens:
/// Filters (time range, goals, activities, tags, session template, program day; each chip adds its
/// section) and the open chart's settings.
struct AnalyticsFiltersPane: View {
    @Bindable var model: AnalyticsModel
    let hide: () -> Void
    @Binding var picker: AnalyticsView.Picker?
    @State private var shown: Set<String> = []
    @State private var filtersOpen = true
    @State private var chartOpen = true

    static let sections: [(id: String, label: String)] = [
        ("time", "Time range"), ("goals", "Goals"), ("activities", "Activities"), ("tags", "Tags"),
        ("templates", "Session template"), ("programDays", "Program day"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            SidePaneHeader(title: "Filters", subtitle: "\(model.filters.activeCount) active", canReset: model.filters.isActive,
                           hideLabel: "Collapse filters panel",
                           reset: { model.filters = AnalyticsFilters(); shown = [] }, hide: hide)
            ScrollView {
                VStack(alignment: .leading, spacing: Metric.spacing("lg") - Metric.spacing("2xs")) {
                    group("FILTERS", open: $filtersOpen) {
                        FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: 8) {
                            ForEach(Self.sections, id: \.id) { section in
                                let on = shown.contains(section.id) || isSet(section.id)
                                Button(section.label) { if on { clear(section.id) } else { shown.insert(section.id) } }
                                    .buttonStyle(ChipStyle(on: on))
                            }
                        }
                        .padding(.top, Metric.spacing("xs"))
                        ForEach(Self.sections, id: \.id) { section in
                            if shown.contains(section.id) || isSet(section.id) { filterSection(section.id, section.label) }
                        }
                    }
                    Rectangle().fill(Palette.border).frame(height: 1)
                    group("CHART", open: $chartOpen) {
                        if let current = model.current {
                            Text(current.name).font(Metric.font("lg", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                            AnalyticsChartControls(model: model, visualization: current)
                        } else {
                            FGText("Choose a chart to configure its controls.", size: .xs, tone: .muted)
                        }
                    }
                }
                .padding(Metric.spacing("lg"))
            }
        }
        .onAppear { shown = Set(Self.sections.map(\.id).filter(isSet)) }
    }

    private func group<Content: View>(_ title: String, open: Binding<Bool>, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            HStack {
                Text(title).font(Metric.font("xs", weight: .bold)).tracking(1).foregroundStyle(Palette.textSecondary)
                Spacer()
                Button(open.wrappedValue ? "Hide" : "Show") { open.wrappedValue.toggle() }
                    .font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textSecondary).buttonStyle(.plain)
            }
            if open.wrappedValue { content() }
        }
    }

    private func isSet(_ id: String) -> Bool {
        let filters = model.filters
        switch id {
        case "time": return filters.start != nil || filters.end != nil
        case "goals": return !filters.goalIds.isEmpty
        case "activities": return !filters.activityIds.isEmpty || !filters.groupIds.isEmpty
        case "tags": return filters.tagIds != nil
        case "templates": return !filters.templateIds.isEmpty
        default: return !filters.programDayIds.isEmpty
        }
    }

    private func clear(_ id: String) {
        shown.remove(id)
        switch id {
        case "time": model.filters.start = nil; model.filters.end = nil
        case "goals": model.filters.goalIds = []
        case "activities": model.filters.activityIds = []; model.filters.groupIds = []
        case "tags": model.filters.tagIds = nil
        case "templates": model.filters.templateIds = []
        default: model.filters.programDayIds = []
        }
    }

    @ViewBuilder private func filterSection(_ id: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack {
                Text(label).font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                Spacer()
                Button("Remove") { clear(id) }.font(Metric.font("xs")).foregroundStyle(Palette.textSecondary).buttonStyle(.plain)
                    .accessibilityLabel("Remove \(label.lowercased()) filter")
            }
            switch id {
            case "time": timeRange
            case "goals":
                pickButton(model.filters.goalIds.isEmpty ? "Any goal" : "\(model.filters.goalIds.count) goal\(model.filters.goalIds.count == 1 ? "" : "s")") { picker = .goals }
                WebCheckbox(label: "Include sub-goals", isOn: $model.filters.includeDescendants)
                WebCheckbox(label: "Include activities inherited from parent goals", isOn: $model.filters.includeInheritedActivities)
            case "activities":
                pickButton(model.filters.activityIds.isEmpty ? "Any activity"
                           : "\(model.filters.activityIds.count) activit\(model.filters.activityIds.count == 1 ? "y" : "ies")") { picker = .activities }
            case "tags":
                checklist((model.tagCatalog.value?["tags"]?.array ?? []).filter { $0["archived_at"]?.string == nil }
                              .compactMap { t in t["id"]?.string.map { ($0, t["name"]?.string ?? "Tag") } },
                          Binding(get: { model.filters.tagIds ?? [] }, set: { model.filters.tagIds = $0 }))
                WebCheckbox(label: "Only exactly these tags", isOn: Binding(get: { model.filters.tagMatch == "exact" },
                                                                            set: { model.filters.tagMatch = $0 ? "exact" : "all" }))
            case "templates":
                checklist(model.templates.compactMap { t in t["id"]?.string.map { ($0, t["name"]?.string ?? "Template") } }, $model.filters.templateIds)
            default:
                checklist(model.programDayChoices.map { ($0.id, $0.name) }, $model.filters.programDayIds)
            }
        }
        .padding(Metric.spacing("md"))
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
    }

    private var timeRange: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            dayField("From", value: $model.filters.start)
            dayField("To", value: $model.filters.end)
            HStack(spacing: Metric.spacing("sm")) {
                ForEach([(7, "7 days"), (30, "30 days"), (90, "90 days")], id: \.0) { days, label in
                    Button(label) {
                        let today = Date()
                        model.filters.end = ChartGrain.dayKey(today, timeZone: model.timeZone)
                        model.filters.start = ChartGrain.dayKey(today.addingTimeInterval(-Double(days - 1) * 86_400), timeZone: model.timeZone)
                    }
                    .buttonStyle(SmallButtonStyle())
                }
            }
        }
    }

    private func dayField(_ title: String, value: Binding<String?>) -> some View {
        HStack {
            Text(title).font(Metric.font("md")).foregroundStyle(Palette.textPrimary)
            Spacer()
            if value.wrappedValue == nil {
                Button("Any") { value.wrappedValue = ChartGrain.dayKey(Date(), timeZone: model.timeZone) }.buttonStyle(SmallButtonStyle())
            } else {
                DatePicker(title, selection: Binding(get: { ChartGrain.dateFor(value.wrappedValue ?? "") },
                                                     set: { value.wrappedValue = ChartGrain.dayKey($0, timeZone: .current) }),
                           displayedComponents: .date)
                    .labelsHidden()
                Button { value.wrappedValue = nil } label: { Image(systemName: "xmark").font(.system(size: 11)) }
                    .buttonStyle(.plain).foregroundStyle(Palette.textSecondary).accessibilityLabel("Clear \(title.lowercased())")
            }
        }
    }

    private func pickButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(label).font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.textSecondary)
            }
            .settingsField(.compact)
        }
        .buttonStyle(.plain)
    }

    private func checklist(_ options: [(String, String)], _ selection: Binding<[String]>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if options.isEmpty { Text("None yet.").font(Metric.font("sm")).foregroundStyle(Palette.textMuted) }
            ForEach(options, id: \.0) { id, name in
                WebCheckbox(label: name, isOn: Binding(get: { selection.wrappedValue.contains(id) }, set: { on in
                    selection.wrappedValue = on ? selection.wrappedValue + [id] : selection.wrappedValue.filter { $0 != id }
                }))
            }
        }
    }
}

/// A filter chip: outlined, filled when its filter is on.
struct ChipStyle: ButtonStyle {
    var on: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Metric.font("xs", weight: .medium)).foregroundStyle(on ? AnyShapeStyle(Color.white) : AnyShapeStyle(Palette.textPrimary))
            .padding(.horizontal, Metric.spacing("sm") + Metric.spacing("2xs") / 2).frame(minHeight: 34)
            .background(on ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(Palette.card), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(on ? Palette.brand : Palette.border, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// The open chart's settings (each visualization's Controls): measure, bucket size, group by, markers,
/// buckets, metric.
struct AnalyticsChartControls: View {
    let model: AnalyticsModel
    let visualization: AnalyticsModel.Visualization

    private func binding(_ key: String, _ fallback: String) -> Binding<String> {
        Binding(get: { model.state[key]?.string ?? fallback }, set: { model.state[key] = .string($0) })
    }

    private func label(_ text: String) -> some View {
        Text(text).font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            switch (model.category ?? "", visualization.id) {
            case ("sessions", "sessionTrends"):
                label("Measure")
                ToggleTabs(items: [("sessions", "Sessions"), ("duration", "Time")], value: binding("measure", "sessions"))
                grain
                label("Group by")
                SettingsSelect(options: [("", "Nothing"), ("template", "Session template"), ("programDay", "Program day")],
                               value: binding("groupBy", ""), size: .compact)
            case ("activities", "activityTrends"):
                label("Measure")
                ToggleTabs(items: [("count", "Activities"), ("duration", "Time")], value: binding("measure", "count"))
                grain
            case ("sessions", "startDistribution"):
                let markers = model.state["markers"]?.array?.compactMap(\.string) ?? ["start"]
                label("Show")
                ForEach([("start", "Session Start"), ("end", "Session End")], id: \.0) { marker in
                    WebCheckbox(label: marker.1, isOn: Binding(get: { markers.contains(marker.0) }, set: { on in
                        var next = markers.filter { $0 != marker.0 }
                        if on { next.append(marker.0) }
                        if !next.isEmpty { model.state["markers"] = .array(next.map(JSONValue.string)) }
                    }))
                }
            case ("sessions", "durationHistogram"):
                let count = Int(model.state["bucketCount"]?.number ?? 5)
                Stepper("Buckets: \(count)", value: Binding(get: { count }, set: { model.state["bucketCount"] = .number(Double($0)) }), in: 1...30)
                    .font(Metric.font("md"))
            case ("activities", "metricProgress"):
                let metrics = model.activities.first { $0["id"]?.string == model.activityId }?["metric_definitions"]?.array ?? []
                if metrics.isEmpty {
                    label("Choose an activity with metrics on the chart.")
                } else {
                    label("Metric")
                    SettingsSelect(options: metrics.compactMap { metric in metric["id"]?.string.map { ($0, metric["name"]?.string ?? "") } },
                                   value: Binding(get: { model.state["metric"]?.string ?? metrics.first { $0["track_progress"]?.bool != false }?["id"]?.string ?? "" },
                                                  set: { model.state["metric"] = .string($0) }), size: .compact)
                }
            default:
                label("This chart has no settings.")
            }
        }
    }

    @ViewBuilder private var grain: some View {
        label("Bucket size")
        ToggleTabs(items: [("auto", "Auto"), ("day", "Day"), ("week", "Week"), ("month", "Month")], value: binding("grain", "auto"))
    }
}
