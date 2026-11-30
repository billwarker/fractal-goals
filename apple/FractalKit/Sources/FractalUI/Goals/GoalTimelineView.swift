import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// GoalActivityHeatmap.jsx: the goal's calendar in its colour (activities per day, with event, milestone
/// and paused marks), its legend and summary, then GoalTimelineFeed's recent events.
struct GoalTimelineView: View {
    @State var model: GoalTimelineModel
    let goalModel: GoalDetailModel
    let color: String
    @Binding var path: [Route]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let byDate = Dictionary(model.days.compactMap { day in day["date"]?.string.map { ($0, day) } }, uniquingKeysWith: { first, _ in first })
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Palette.border).frame(height: 1).padding(.bottom, 18)
            HStack {
                Text("Timeline").font(Metric.font("md", weight: .bold)).foregroundStyle(Palette.textPrimary).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { model.includeChildren.toggle() } label: {
                    HStack(spacing: 6) {
                        PickerCheck(checked: model.includeChildren).scaleEffect(0.8).frame(width: 16, height: 16)
                        Text("Include children").font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, Metric.spacing("sm"))
            if let notice = model.stale ? "Showing what this phone kept. Connect to refresh." : nil {
                Text(notice).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            }
            if model.calendar == nil {
                ProgressView("Loading timeline calendar…").font(Metric.font("sm")).padding(.vertical, Metric.spacing("md"))
            } else {
                if (model.calendar?["total_activities"]?.number ?? 0) == 0 {
                    Text("No work recorded yet. Timeline events appear as markers.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                }
                CalendarHeatmapView(
                    days: Array(byDate.keys),
                    level: { GoalTimelineModel.level(activities: byDate[$0]?["activities"]?.number ?? 0) },
                    label: { byDate[$0].map(GoalTimelineModel.dayLabel) ?? $0 },
                    selected: model.selectedDate,
                    select: { model.selectedDate = $0 },
                    showsPreview: false, cellSize: 20, showsYears: true, accent: color,
                    markers: { date in
                        let day = byDate[date]
                        return ((day?["milestones"]?.number ?? 0) > 0, (day?["events"]?.number ?? 0) > 0, day?["paused"]?.bool == true)
                    })
                    .padding(.top, -5)
                legend
                Text(model.selectedDate.flatMap { byDate[$0] }.map(GoalTimelineModel.dayLabel) ?? model.summary)
                    .font(Metric.font("xs")).foregroundStyle(Palette.textPrimary).padding(.top, Metric.spacing("sm")).padding(.bottom, Metric.spacing("xs"))
            }
            feed
        }
        .task { await model.load() }
    }

    private var legend: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                HStack(spacing: Metric.spacing("xs")) {
                    Text("Activities/day").foregroundStyle(Palette.textMuted)
                    ForEach(Array(["0", "1", "2–3", "4–6", "7+"].enumerated()), id: \.offset) { index, label in
                        HStack(spacing: Metric.spacing("2xs")) {
                            RoundedRectangle(cornerRadius: 2).fill(cellFill(index)).frame(width: 10, height: 10)
                            Text(label)
                        }
                    }
                }
                HStack(spacing: 5) {
                    HStack(spacing: Metric.spacing("xs")) { Circle().fill(Palette.textSecondary).frame(width: 4, height: 4); Text("Events") }
                    HStack(spacing: Metric.spacing("xs")) { Rectangle().fill(Palette.textPrimary).frame(width: 5, height: 5).rotationEffect(.degrees(45)); Text("Milestone") }
                    HStack(spacing: Metric.spacing("xs")) { RoundedRectangle(cornerRadius: 2).strokeBorder(Palette.textMuted, lineWidth: 1).frame(width: 9, height: 9); Text("Paused") }
                }
                .foregroundStyle(Palette.textMuted)
            }
            .font(Metric.font(size: 10)).foregroundStyle(Palette.textSecondary)
        }
        .padding(.top, Metric.spacing("sm"))
    }

    private func cellFill(_ level: Int) -> AnyShapeStyle {
        switch level {
        case 0: AnyShapeStyle(ColorMix("color-text-muted", 18, "transparent"))
        case 4: AnyShapeStyle(Color(hex: color))
        default: AnyShapeStyle(ColorMix(.hex(color), [25, 45, 70][level - 1], "color-bg-card"))
        }
    }

    /// GoalTimelineFeed: the chosen day's events, else recent ones, and Load more.
    private var feed: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            Rectangle().fill(Palette.border).frame(height: 1).padding(.top, Metric.spacing("lg"))
            HStack {
                Text(model.selectedDate ?? "Recent events").font(Metric.font("md", weight: .bold)).foregroundStyle(Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if model.selectedDate != nil {
                    Button("Close day") { model.selectedDate = nil }
                        .font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                        .padding(.vertical, 6).padding(.horizontal, 10)
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                }
            }
            if model.loadingEntries, model.entries.isEmpty {
                ProgressView("Loading timeline…").font(Metric.font("sm"))
            }
            ForEach(Array(model.entries.enumerated()), id: \.offset) { _, item in
                TimelineEntryView(entry: GoalTimelineEntry(item), goalModel: goalModel, timeZone: goalModel.timeZone, path: $path)
            }
            if !model.loadingEntries, model.entries.isEmpty {
                Text("No timeline events match these filters\(model.selectedDate != nil ? " on this day" : "").")
                    .font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
            }
            if let total = model.total {
                Text("Showing \(model.entries.count) of \(total) entries").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            }
            if model.hasMore {
                Button("Load more") { Task { await model.loadMore() } }
                    .font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                    .padding(.vertical, 6).padding(.horizontal, Metric.spacing("md"))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
            }
        }
    }
}

/// GoalTimelineEntries' TimelineItem: an activity completion as its card, other events as a labelled card.
struct TimelineEntryView: View {
    let entry: GoalTimelineEntry
    let goalModel: GoalDetailModel
    let timeZone: TimeZone
    @Binding var path: [Route]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let instance = entry.activityInstance {
            ActivityTimelineCard(instance: instance, definition: entry.activityDefinition, progress: entry.progressRecord,
                                 timestamp: entry.timestamp, timeZone: timeZone) {
                if let session = instance["session_id"]?.string, let id = instance["id"]?.string {
                    path.append(.page("/\(goalModel.rootId)/session/\(session)?activityInstanceId=\(id)"))
                }
            }
        } else {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                HStack(alignment: .top, spacing: Metric.spacing("md")) {
                    Text(entry.eventLabel).font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textMuted)
                    Spacer()
                    HStack(spacing: 6) {
                        Text(ActivityTimelineCard.date(entry.timestamp, timeZone))
                        Text(ActivityTimelineCard.time(entry.timestamp, timeZone))
                    }
                    .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                }
                VStack(alignment: .leading, spacing: 5) {
                    FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: 4) {
                        if let goal = entry.goalTitle {
                            Text("\([goal.action, goal.level].filter { !$0.isEmpty }.joined(separator: " ")) goal:")
                                .font(Metric.font("sm", weight: .bold)).foregroundStyle(Palette.textPrimary)
                            icon
                            Text(goal.name).font(Metric.font("sm", weight: .bold)).foregroundStyle(Palette.textPrimary)
                        } else {
                            icon
                            Text(entry.title).font(Metric.font("sm", weight: .bold)).foregroundStyle(Palette.textPrimary)
                        }
                        if let badge = entry.levelBadge {
                            let tint = levelColor
                            Text(badge).font(Metric.font("2xs", weight: .bold)).foregroundStyle(Color(hex: tint))
                                .padding(.vertical, 3).padding(.horizontal, 6)
                                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(ColorMix(.hex(tint), 72, "transparent"), lineWidth: 1))
                        }
                    }
                    let subtitle = [entry.contextText, entry.duration].compactMap { $0 }.joined(separator: " · ")
                    if !subtitle.isEmpty { Text(subtitle).font(Metric.font("xs")).foregroundStyle(Palette.textSecondary) }
                    if !entry.metrics.isEmpty {
                        FlowLayout(spacing: 5, lineSpacing: 5) {
                            ForEach(entry.metrics, id: \.self) { metric in
                                Text(metric).font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textSecondary)
                                    .padding(.vertical, Metric.spacing("xs")).padding(.horizontal, 9)
                                    .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                            }
                        }
                    }
                }
            }
            .padding(Metric.spacing("md"))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
        }
    }

    private var levelColor: String {
        let goal: JSONValue = ["type": .string(entry.goalType ?? "")]
        return entry.completedGoal ? goalModel.levels.completedColor(dark: scheme == .dark) : goalModel.levels.color(for: goal, dark: scheme == .dark)
    }

    @ViewBuilder private var icon: some View {
        if let type = entry.goalType {
            let goal: JSONValue = ["type": .string(type)]
            let dark = scheme == .dark
            GoalIcon(shape: goalModel.levels.icon(for: goal), color: Color(hex: levelColor),
                     secondaryColor: Color(hex: entry.completedGoal ? goalModel.levels.completedSecondaryColor(dark: dark)
                                            : goalModel.levels.secondaryColor(for: goal, dark: dark)), isSmart: false, size: 20)
        }
    }
}

/// common/ActivityTimeline.jsx ActivityTimelineCard, goal-timeline variant: the session's badge and when,
/// "Completed activity: …" and its time, each set's values and yield, the totals, its notes.
struct ActivityTimelineCard: View {
    let instance: JSONValue
    let definition: JSONValue?
    let progress: JSONValue?
    let timestamp: String?
    let timeZone: TimeZone
    let openSession: () -> Void

    var body: some View {
        let sets = instance["sets"]?.array ?? []
        let metrics = definition?["metric_definitions"]?.array ?? []
        let tracked = ProgressAggregations.tracked(metrics)
        let aggregate: ProgressAggregations.Result? = progress?["derived_summary"]?["auto_aggregations"].flatMap { $0.object == nil ? nil : .init(server: $0) }
            ?? (sets.isEmpty || tracked.isEmpty ? nil : ProgressAggregations.compute(sets: sets, definitions: tracked))
        let yields = ProgressAggregations.canComputeYield(tracked)
            ? Dictionary((aggregate?.yieldPerSet ?? []).map { ($0.index, $0.yield) }, uniquingKeysWith: { first, _ in first }) : [:]
        let hasYield = ProgressAggregations.canComputeYield(tracked) && aggregate?.totalYield != nil
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: Metric.spacing("md")) {
                if let session = instance["session_template_name"]?.string ?? instance["session_name"]?.string {
                    Button(action: openSession) {
                        FeedTemplateBadge(name: session, color: SessionCardContent.templateColor(instance))
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("Completed activity").font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textMuted)
                }
                Spacer()
                HStack(spacing: 6) {
                    Text(Self.date(timestamp ?? instance["created_at"]?.string, timeZone)).fontWeight(.semibold)
                    Text(Self.time(timestamp ?? instance["created_at"]?.string, timeZone))
                }
                .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            }
            .padding(.bottom, Metric.spacing("sm"))
            HStack(alignment: .firstTextBaseline) {
                Text("Completed activity: \(instance["name"]?.string ?? instance["definition_name"]?.string ?? "Activity")")
                    .font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                Spacer(minLength: 8)
                if let duration = duration {
                    Label(duration, systemImage: "clock").labelStyle(.titleAndIcon)
                        .font(Metric.font("xs", weight: .medium)).foregroundStyle(Palette.textMuted)
                }
            }
            .padding(.bottom, 6)
            if !(instance["tags"]?.array ?? []).isEmpty { TagBadges(tags: instance["tags"]?.array ?? []).padding(.bottom, Metric.spacing("sm")) }
            if !sets.isEmpty {
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                        setRow(index: index, set: set, metrics: metrics, yield: yields[index])
                    }
                    if hasYield || aggregate?.bestSetIndex != nil {
                        FlowLayout(spacing: Metric.spacing("md"), lineSpacing: 4) {
                            if hasYield, let total = aggregate?.totalYield {
                                (Text("Total yield: ").foregroundStyle(Palette.textMuted)
                                    + Text(ProgressAggregations.format(total)).bold().foregroundStyle(Palette.textSecondary))
                            }
                            if let best = aggregate?.bestSetIndex {
                                let detail = hasYield ? aggregate?.bestSetYield.map { " · \(ProgressAggregations.format($0))" } ?? ""
                                    : metrics.compactMap { metric -> String? in
                                        guard let id = metric["id"]?.string, let value = aggregate?.bestSetValues[id] else { return nil }
                                        return " · \(ProgressAggregations.format(value)) \(metric["unit"]?.string ?? "")"
                                    }.joined()
                                (Text("Best: ").foregroundStyle(Palette.textMuted)
                                    + Text("Set \(best + 1)\(detail)").bold().foregroundStyle(Palette.textSecondary))
                            }
                        }
                        .font(Metric.font("2xs"))
                        .padding(.vertical, Metric.spacing("xs")).padding(.horizontal, Metric.spacing("sm"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .top) {
                            SummaryRail.Line().stroke(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1)
                        }
                        .padding(.top, Metric.spacing("2xs"))
                    }
                }
            } else if let values = instance["metric_values"]?.array, !values.isEmpty {
                FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: 4) {
                    ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                        Text("\(value["name"]?.string ?? ""): \(ProgressAggregations.display(value["value"])) \(value["unit"]?.string ?? "")")
                            .font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                    }
                }
            }
            ForEach(Array((instance["notes"]?.array ?? []).enumerated()), id: \.offset) { _, note in
                HStack(alignment: .top, spacing: 6) {
                    Text(Self.time(note["created_at"]?.string, timeZone)).font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
                    NoteMarkdown(text: note["content"]?.string ?? "")
                }
                .padding(.top, 6)
            }
        }
        .padding(Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
    }

    private var duration: String? {
        let seconds: Double?
        if let start = instance["time_start"]?.string.flatMap(SessionCardContent.parseDate),
           let stop = instance["time_stop"]?.string.flatMap(SessionCardContent.parseDate) {
            seconds = stop.timeIntervalSince(start).rounded(.down)
        } else {
            seconds = instance["duration_seconds"]?.number
        }
        guard let seconds, seconds > 0 else { return nil }
        let whole = Int(seconds)
        return "\(whole / 60):" + String(format: "%02d", whole % 60)
    }

    private func setRow(index: Int, set: JSONValue, metrics: [JSONValue], yield: Double?) -> some View {
        let splits = definition?["split_definitions"]?.array ?? []
        return VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            HStack(alignment: .firstTextBaseline, spacing: Metric.spacing("sm")) {
                Text("#\(index + 1)").font(Metric.font("2xs")).foregroundStyle(Palette.textMuted).frame(minWidth: 20, alignment: .leading)
                FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: 4) {
                    ForEach(Array((set["metrics"]?.array ?? []).enumerated()), id: \.offset) { _, metric in
                        let id = metric["metric_id"]?.string ?? metric["metric_definition_id"]?.string
                        let definition = metrics.first { $0["id"]?.string == id }
                        let split = splits.first { $0["id"]?.string == (metric["split_id"]?.string ?? metric["split_definition_id"]?.string) }
                        let hint = id.flatMap { ProgressHint.text(metricId: $0, setIndex: index, comparison: progress, mode: "percent") }
                        (Text(split?["name"]?.string.map { "\($0) " } ?? "").foregroundStyle(Palette.textMuted)
                            + Text(definition?["name"]?.string.map { "\($0): " } ?? "").foregroundStyle(Palette.textMuted)
                            + Text(ProgressAggregations.display(metric["value"])).foregroundStyle(Palette.textPrimary)
                            + Text(definition?["unit"]?.string.map { " \($0)" } ?? "").foregroundStyle(Palette.textPrimary)
                            + Text(hint.map { " \($0.label)" } ?? "")
                                .foregroundStyle(hint?.tone == .improved ? Palette.success : hint?.tone == .regressed ? Palette.danger : Palette.textMuted))
                            .font(Metric.font("sm"))
                    }
                }
            }
            if let yield {
                Text("Yield: \(ProgressAggregations.format(yield))").font(Metric.font("2xs", weight: .semibold)).foregroundStyle(Palette.textSecondary)
                    .padding(.leading, 28)
            }
        }
        .padding(.vertical, 6).padding(.horizontal, Metric.spacing("sm"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
    }

    static func date(_ text: String?, _ zone: TimeZone) -> String {
        guard let date = text.flatMap(SessionCardContent.parseDate) else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "MMM d, yyyy"
        return formatter.string(from: date)
    }

    static func time(_ text: String?, _ zone: TimeZone) -> String {
        guard let date = text.flatMap(SessionCardContent.parseDate) else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
    }
}
