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
                    // .empty, a paragraph: its margin keeps the heatmap's year row clear of it.
                    Text("No work recorded yet. Timeline events appear as markers.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                        .padding(.bottom, Metric.spacing("lg"))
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
                    },
                    // As on the web (CalendarHeatmap scrollToLatest): open on the latest weeks, not the distant past.
                    scrollToLatest: true)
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

/// common/ActivityTimeline.jsx ActivityTimelineCard. The default variant (the Session Detail Progress
/// pane's past sessions): the date and duration, the session's badge, each set's values with their
/// change, its yield and change, the totals, and the notes. The goal-timeline variant leads with the
/// session's badge and when, then "Completed activity: …" and its time.
struct ActivityTimelineCard: View {
    enum Variant { case `default`, goalTimeline }

    private enum Web {
        static let cardRadius: CGFloat = 6 // web: client/src/components/common/ActivityTimeline.module.css
        static let headerGap: CGFloat = 6 // web: client/src/components/common/ActivityTimeline.module.css
        static let setNumberWidth: CGFloat = 20 // web: client/src/components/common/ActivityTimeline.module.css
        static let setInset: CGFloat = 28 // web: client/src/components/common/ActivityTimeline.module.css
        static let noteTimeWidth: CGFloat = 50 // web: client/src/components/common/ActivityTimeline.module.css
        static let clockSize: CGFloat = 11 // web: client/src/components/common/ActivityTimeline.jsx
    }

    let instance: JSONValue
    let definition: JSONValue?
    let progress: JSONValue?
    var timestamp: String? = nil
    let timeZone: TimeZone
    var variant: Variant = .goalTimeline
    /// deltaDisplayMode: "percent" or "absolute".
    var deltaMode = "percent"
    /// The session's link; without one the badge is plain, as when ProgressPanel passes no getSessionHref.
    var openSession: (() -> Void)? = nil

    var body: some View {
        let sets = instance["sets"]?.array ?? []
        let metrics = definition?["metric_definitions"]?.array ?? []
        let tracked = ProgressAggregations.tracked(metrics)
        let aggregate: ProgressAggregations.Result? = progress?["derived_summary"]?["auto_aggregations"].flatMap { $0.object == nil ? nil : .init(server: $0) }
            ?? (sets.isEmpty || tracked.isEmpty ? nil : ProgressAggregations.compute(sets: sets, definitions: tracked))
        let yieldEligible = ProgressAggregations.canComputeYield(tracked)
        let yields = yieldEligible
            ? Dictionary((aggregate?.yieldPerSet ?? []).map { ($0.index, $0.yield) }, uniquingKeysWith: { first, _ in first }) : [:]
        let isFirst = progress?["is_first_instance"]?.bool == true
        let previous = progress?["derived_summary"]?["prev_auto_aggregations"]
        let prevYields: [Int: Double] = yieldEligible && !isFirst
            ? Dictionary((previous?["yield_per_set"]?.array ?? []).compactMap { row -> (Int, Double)? in
                guard let index = row["set_index"]?.number.map(Int.init), let value = row["yield"]?.number else { return nil }
                return (index, value)
            }, uniquingKeysWith: { first, _ in first }) : [:]
        let hasYield = yieldEligible && aggregate?.totalYield != nil
        let instanceTags = instance["tags"]?.array ?? []
        let instanceTagIds = Set(instanceTags.compactMap { $0["id"]?.string })
        VStack(alignment: .leading, spacing: 0) {
            if variant == .goalTimeline { goalHeader } else { defaultHeader }
            if !instanceTags.isEmpty {
                TagBadges(tags: instanceTags).padding(.top, Metric.spacing("2xs")).padding(.bottom, Metric.spacing("sm"))
            }
            if !sets.isEmpty {
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                        setRow(index: index, set: set, metrics: metrics,
                               yield: yields[index], yieldDelta: ActivityCardContent.yieldDelta(current: yields[index], previous: prevYields[index], mode: deltaMode),
                               tags: (set["tags"]?.array ?? []).filter { !instanceTagIds.contains($0["id"]?.string ?? "") })
                    }
                    if hasYield || aggregate?.bestSetIndex != nil {
                        FlowLayout(spacing: Metric.spacing("md"), lineSpacing: 4) {
                            if hasYield, let total = aggregate?.totalYield {
                                let delta = isFirst ? nil
                                    : ActivityCardContent.yieldDelta(current: total, previous: previous?["total_yield"]?.number, mode: deltaMode)
                                HStack(alignment: .firstTextBaseline, spacing: Metric.spacing("xs")) {
                                    FGText("Total yield:", size: .xxs, tone: .muted)
                                    FGText(ProgressAggregations.format(total), size: .xxs, tone: .secondary, weight: .semibold)
                                    if let delta { indicator(delta.label, improved: delta.improved) }
                                }
                            }
                            if let best = aggregate?.bestSetIndex {
                                let detail = hasYield ? aggregate?.bestSetYield.map { " · \(ProgressAggregations.format($0))" } ?? ""
                                    : metrics.compactMap { metric -> String? in
                                        guard let id = metric["id"]?.string, let value = aggregate?.bestSetValues[id] else { return nil }
                                        return " · \(ProgressAggregations.format(value)) \(metric["unit"]?.string ?? "")"
                                    }.joined()
                                HStack(alignment: .firstTextBaseline, spacing: Metric.spacing("xs")) {
                                    FGText("Best:", size: .xxs, tone: .muted)
                                    FGText("Set \(best + 1)\(detail)", size: .xxs, tone: .secondary, weight: .semibold)
                                }
                            }
                        }
                        .padding(.vertical, Metric.spacing("xs")).padding(.horizontal, Metric.spacing("sm"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .top) {
                            SummaryRail.Line().stroke(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1)
                        }
                        .padding(.top, Metric.spacing("2xs"))
                    }
                }
            } else if let values = instance["metric_values"]?.array, !values.isEmpty {
                FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: Metric.spacing("sm")) {
                    ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                        let id = value["metric_definition_id"]?.string ?? value["metric_id"]?.string
                        metricRow(Text("\(value["name"]?.string ?? ""): \(ProgressAggregations.display(value["value"])) \(value["unit"]?.string ?? "")"),
                                  hint: id.flatMap { ProgressHint.text(metricId: $0, comparison: progress, mode: deltaMode) })
                    }
                }
            }
            notes
        }
        .padding(Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Web.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Web.cardRadius).strokeBorder(Palette.border, lineWidth: 1))
    }

    private var when: String? { timestamp ?? instance["session_date"]?.string ?? instance["created_at"]?.string }

    @ViewBuilder private var sessionBadge: some View {
        if let session = instance["session_template_name"]?.string ?? instance["session_name"]?.string {
            let badge = FeedTemplateBadge(name: session, color: SessionCardContent.templateColor(instance))
            if let openSession {
                Button(action: openSession) { badge }.buttonStyle(.plain)
            } else {
                badge
            }
        }
    }

    /// .timelineCardHeader, then the session's badge under it.
    @ViewBuilder private var defaultHeader: some View {
        HStack(alignment: .center) {
            FGText(Self.date(when, timeZone), size: .xs, tone: .success, weight: .medium)
            Spacer(minLength: Web.headerGap)
            if let duration {
                HStack(spacing: Metric.spacing("xs")) {
                    Image(systemName: "clock").font(Metric.font(size: Web.clockSize)).foregroundStyle(Palette.textMuted)
                    FGText(duration, size: .xxs, tone: .muted)
                }
                .fixedSize()
            }
        }
        .padding(.bottom, Web.headerGap)
        if instance["session_name"]?.string != nil {
            sessionBadge.padding(.bottom, Metric.spacing("sm"))
        }
    }

    @ViewBuilder private var goalHeader: some View {
        HStack(alignment: .top, spacing: Metric.spacing("md")) {
            if instance["session_template_name"]?.string ?? instance["session_name"]?.string != nil {
                sessionBadge
            } else {
                FGText("Completed activity", size: .xs, tone: .muted, weight: .semibold)
            }
            Spacer()
            HStack(spacing: Web.headerGap) {
                Text(Self.date(when, timeZone)).fontWeight(.semibold)
                Text(Self.time(when, timeZone))
            }
            .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
        }
        .padding(.bottom, Metric.spacing("sm"))
        HStack(alignment: .firstTextBaseline) {
            Text("Completed activity: \(instance["name"]?.string ?? instance["definition_name"]?.string ?? "Activity")")
                .font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
            Spacer(minLength: Metric.spacing("sm"))
            if let duration = duration {
                Label(duration, systemImage: "clock").labelStyle(.titleAndIcon)
                    .font(Metric.font("xs", weight: .medium)).foregroundStyle(Palette.textMuted)
            }
        }
        .padding(.bottom, Web.headerGap)
    }

    /// .timelineCardNotes: a rule, then each note's time, its set, and its text.
    @ViewBuilder private var notes: some View {
        let notes = instance["notes"]?.array ?? []
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                    HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                        FGText(Self.time(note["created_at"]?.string, timeZone), size: .xxs, tone: .muted)
                            .frame(minWidth: Web.noteTimeWidth, alignment: .leading)
                        if let set = note["set_index"]?.number {
                            FGText("Set \(Int(set) + 1)", size: .xxs, tone: .secondary)
                                .padding(.vertical, Metric.spacing("2xs")).padding(.horizontal, Metric.spacing("xs"))
                                .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                .fixedSize()
                        }
                        NoteMarkdown(text: note["content"]?.string ?? "")
                    }
                }
            }
            .padding(.top, Metric.spacing("sm"))
            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
            .padding(.top, Metric.spacing("sm"))
        }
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

    /// .timelineProgressIndicator: "(▲14.3%)" in the change's colour.
    private func indicator(_ label: String, improved: Bool?) -> some View {
        FGText(label, size: .xs, tone: improved == true ? .success : improved == false ? .danger : .muted, weight: .medium)
            .fixedSize()
    }

    /// .timelineMetricRow: the value on the input's background, then its change.
    private func metricRow(_ label: Text, hint: (label: String, tone: ProgressHint.Tone)?) -> some View {
        HStack(spacing: Web.headerGap) {
            label.font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                .padding(.vertical, Metric.spacing("2xs")).padding(.horizontal, Metric.spacing("sm"))
                .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            if let hint {
                indicator(hint.label, improved: hint.tone == .improved ? true : hint.tone == .regressed ? false : nil)
            }
        }
        .fixedSize()
    }

    /// .timelineSet at phone width: "#n" and the values, then the yield and the set's own tags under
    /// the values.
    private func setRow(index: Int, set: JSONValue, metrics: [JSONValue], yield: Double?,
                        yieldDelta: (label: String, improved: Bool?)?, tags: [JSONValue]) -> some View {
        let splits = definition?["split_definitions"]?.array ?? []
        return VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                FGText("#\(index + 1)", size: .xxs, tone: .muted).frame(minWidth: Web.setNumberWidth, alignment: .leading)
                FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: Metric.spacing("sm")) {
                    ForEach(Array((set["metrics"]?.array ?? []).enumerated()), id: \.offset) { _, metric in
                        let id = metric["metric_id"]?.string ?? metric["metric_definition_id"]?.string
                        let definition = metrics.first { $0["id"]?.string == id }
                        let split = splits.first { $0["id"]?.string == (metric["split_id"]?.string ?? metric["split_definition_id"]?.string) }
                        let label = (split?["name"]?.string.map {
                                Text("\($0)  ").font(Metric.font("2xs", weight: .semibold)).foregroundStyle(Palette.textMuted)
                            } ?? Text(""))
                            + Text(definition?["name"]?.string.map { "\($0): " } ?? "").foregroundStyle(Palette.textMuted)
                            + Text(ProgressAggregations.display(metric["value"]))
                            + Text(definition?["unit"]?.string.map { " \($0)" } ?? "").foregroundStyle(Palette.textMuted)
                        metricRow(label, hint: id.flatMap { ProgressHint.text(metricId: $0, setIndex: index, comparison: progress, mode: deltaMode) })
                    }
                }
            }
            if let yield {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    FGText("Yield: \(ProgressAggregations.format(yield))", size: .xxs, tone: .secondary, weight: .semibold)
                    if let yieldDelta, progress?["is_first_instance"]?.bool != true {
                        Text(" ")
                        indicator(yieldDelta.label, improved: yieldDelta.improved)
                    }
                }
                .padding(.leading, Web.setInset)
            }
            if !tags.isEmpty { TagBadges(tags: tags).padding(.leading, Web.setInset) }
        }
        .padding(.vertical, Metric.spacing("xs")).padding(.horizontal, Metric.spacing("sm"))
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
