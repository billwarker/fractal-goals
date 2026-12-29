import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// components/sessions/ActivityCard.jsx at phone width: the status, group and average, the name and its
/// time, then each set's values with the totals beneath, or the single values.
struct ActivityCardView: View {
    let content: ActivityCardContent

    var body: some View {
        WorkCardShell {
            CompletionCheckBadge(checked: content.completed, inProgress: content.inProgress, paused: content.paused,
                                 label: content.status)
                .padding(.top, Metric.spacing("2xs"))
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                if content.group != nil || content.average != nil {
                    FlowLayout(spacing: 5, alignment: .bottom) {
                        if let group = content.group { Text(group) }
                        if content.group != nil, content.average != nil { Text("•").opacity(0.75) }
                        if let average = content.average { Text("Avg \(average)") }
                    }
                    .font(Metric.font("2xs"))
                    .foregroundStyle(Palette.textMuted)
                    .padding(.bottom, Metric.spacing("2xs"))
                }
                WorkTitleRow(name: content.name, duration: content.duration)
                if !content.tags.isEmpty { TagBadges(tags: content.tags).padding(.top, 3) }
                if !content.sets.isEmpty {
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        ForEach(content.sets, id: \.index) { SetRowView(row: $0) }
                        if !content.summary.isEmpty { SummaryRail(rows: content.summary) }
                    }
                    .setsRail()
                    .padding(.top, Metric.spacing("xs"))
                }
                if !content.singleMetrics.isEmpty {
                    // 4 pt margins, collapsed with the title row's 2 pt.
                    FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: 8, alignment: .bottom) {
                        ForEach(content.singleMetrics, id: \.metricId) { MetricText(metric: $0, size: 12) }
                    }
                    .padding(.top, Metric.spacing("2xs"))
                }
                if let description = content.description {
                    Text(description).font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
                        .lineHeight(11, 17.05).padding(.vertical, Metric.spacing("xs"))
                }
                if let notes = content.notes {
                    HStack(spacing: 5) {
                        Image(systemName: "lightbulb").font(.system(size: 11))
                        Text(notes).font(Metric.font("2xs")).italic()
                    }
                    .foregroundStyle(Palette.success)
                }
            }
        }
    }
}

/// The card every work item sits in (.activityCard.activityCardInstance): the status beside the content.
struct WorkCardShell<Badge: View, Content: View>: View {
    @ViewBuilder let badge: Badge
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            badge
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
        // 10 pt inside a 1 pt CSS border.
        .padding(11)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
    }
}

/// The name and, at the far side, the time worked in green monospace.
struct WorkTitleRow: View {
    let name: String
    let duration: String?

    var body: some View {
        HStack(alignment: .center, spacing: Metric.spacing("sm")) {
            Text(name)
                .font(Metric.font("sm", weight: .medium))
                .foregroundStyle(Palette.textPrimary)
                .lineHeight(13, 20.15)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let duration {
                Text(duration).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(Palette.success)
            }
        }
        .padding(.bottom, Metric.spacing("2xs"))
    }
}

extension View {
    /// .setsContainer: an 8 pt indent behind a 2 pt rule. Its 6 pt top margin collapses with the title
    /// row's 2 pt, so callers add 4.
    func setsRail() -> some View {
        padding(.leading, 8)
            .overlay(alignment: .leading) { Rectangle().fill(Palette.border).frame(width: 2) }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One set at phone width: its label, its values (or its splits side by side), its tags, and its
/// yield on the far side.
struct SetRowView: View {
    let row: ActivityCardContent.SetRow

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            Text("SET \(row.index + 1)").font(Metric.font(size: 10)).foregroundStyle(Palette.textMuted).lineHeight(10, 15.5)
            if row.splits.isEmpty {
                if !row.metrics.isEmpty {
                    FlowLayout(spacing: Metric.spacing("md"), lineSpacing: 2, alignment: .bottom) {
                        ForEach(row.metrics, id: \.metricId) { MetricText(metric: $0, size: 11) }
                    }
                }
            } else {
                HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                    ForEach(Array(row.splits.enumerated()), id: \.offset) { _, split in
                        VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                            Text(split.name).font(Metric.font("2xs", weight: .bold)).foregroundStyle(Palette.textSecondary)
                                .padding(.bottom, Metric.spacing("2xs"))
                            ForEach(split.metrics, id: \.metricId) { MetricText(metric: $0, size: 11) }
                        }
                        .padding(.vertical, 7)
                        .padding(.horizontal, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(ThemeColor("color-bg-secondary"), in: RoundedRectangle(cornerRadius: 3))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.border, lineWidth: 1))
                    }
                }
            }
            if !row.tags.isEmpty { TagBadges(tags: row.tags) }
            if let yield = row.yield {
                Text("= \(yield)").font(Metric.font("2xs")).foregroundStyle(Palette.textMuted).lineHeight(11, 17.05)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}

/// "Tempo: 162 bpm (▲2.5%)": the name muted, the value bold, the change coloured.
struct MetricText: View {
    let metric: ActivityCardContent.SetRow.Metric
    let size: CGFloat

    var body: some View {
        var text = Text("\(metric.name):").foregroundStyle(Palette.textMuted)
            + Text(" ") + Text(metric.value).bold().foregroundStyle(Palette.textSecondary)
        if let hint = metric.hint {
            let tone: ThemeColor = metric.improved == true ? Palette.success : metric.improved == false ? Palette.danger : Palette.textMuted
            text = text + Text(" ") + Text(hint).font(Metric.font("2xs", weight: .semibold)).foregroundStyle(tone)
        }
        return text.font(Metric.font(size: size)).lineHeight(size, size * 1.55)
    }
}

/// components/common/ActivitySummaryRail.jsx, compact: the totals after a dashed rule, "·" between.
struct SummaryRail: View {
    let rows: [ActivityCardContent.Summary]

    var body: some View {
        FlowLayout(spacing: 0, lineSpacing: 2, alignment: .bottom) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                // The "·" before every metric after the first, 6 pt either side, then the 6 pt gap.
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if index > 0 { Text("·").foregroundStyle(Palette.textMuted).padding(.horizontal, 6) }
                    Text(row.label).foregroundStyle(Palette.textMuted)
                    (Text(row.value).foregroundStyle(Palette.textPrimary)
                        + Text(row.delta.map { " \($0)" } ?? "")
                        .foregroundStyle(row.improved == true ? Palette.success : row.improved == false ? Palette.danger : Palette.textMuted))
                        .fontWeight(.semibold)
                }
            }
        }
        .font(Metric.font("2xs"))
        .lineHeight(11, 17.05)
        .padding(.top, Metric.spacing("xs"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) {
            Line().stroke(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1)
        }
        .padding(.top, Metric.spacing("2xs"))
    }

    struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
    }
}

/// components/sessions/CircuitWorkSummaryCard.jsx: a circuit's rounds and each member's values.
struct CircuitCardView: View {
    let circuit: JSONValue
    let activities: [String: JSONValue]
    let instances: [JSONValue]

    var body: some View {
        let rounds = circuit["rounds"]?.array ?? []
        let tags = CircuitSummaryTags(circuit: circuit, instances: instances)
        let roundCount = circuit["round_count"]?.number.map(Int.init) ?? rounds.count
        let completed = circuit["status"]?.string == "completed" || !(circuit["completed_at"]?.isNull ?? true)
        let paused = circuit["is_paused"]?.bool ?? false
        let inProgress = !completed && !paused
            && (circuit["status"]?.string == "active" || !(circuit["time_start"]?.isNull ?? true))
        WorkCardShell {
            CompletionCheckBadge(checked: completed, inProgress: inProgress, paused: paused,
                                 label: paused ? "Paused circuit" : completed ? "Completed circuit"
                                     : inProgress ? "In-progress circuit" : "Incomplete circuit")
                .padding(.top, Metric.spacing("2xs"))
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                Text("Circuit  •  \(roundCount) \(roundCount == 1 ? "round" : "rounds")")
                    .font(Metric.font("2xs")).foregroundStyle(Palette.textMuted).padding(.bottom, Metric.spacing("2xs"))
                WorkTitleRow(name: circuit["name"]?.string ?? "Activity Circuit",
                             duration: circuit["duration_seconds"]?.number.map(SessionCardContent.short))
                if !tags.circuit.isEmpty { TagBadges(tags: tags.circuit).padding(.top, Metric.spacing("2xs")) }
                if !rounds.isEmpty {
                    VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                        ForEach(Array(rounds.enumerated()), id: \.offset) { index, round in
                            roundView(round, tags: tags.rounds[index], index: index, last: index == rounds.count - 1)
                        }
                    }
                    .setsRail()
                    .padding(.top, Metric.spacing("xs"))
                }
            }
        }
    }

    private func roundView(_ round: JSONValue, tags: CircuitSummaryTags.Round, index: Int, last: Bool) -> some View {
        let number = round["round_number"]?.number.map(Int.init) ?? index + 1
        let slots = Dictionary((circuit["slots"]?.array ?? []).compactMap { slot in slot["id"]?.string.map { ($0, slot) } },
                               uniquingKeysWith: { first, _ in first })
        let members = round["members"]?.array ?? []
        return VStack(alignment: .leading, spacing: 5) {
            Text("ROUND \(number)").font(Metric.font("2xs", weight: .semibold)).foregroundStyle(Palette.textMuted)
            if !tags.tags.isEmpty { TagBadges(tags: tags.tags) }
            ForEach(Array(members.enumerated()), id: \.offset) { memberIndex, member in
                let slot = member["circuit_run_slot_id"]?.string.flatMap { slots[$0] }
                let definition = slot?["activity_definition_id"]?.string.flatMap { activities[$0] }
                let name = slot?["activity_name"]?.string ?? definition?["name"]?.string ?? "Activity \(memberIndex + 1)"
                HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                    Text("\(number).\(memberIndex + 1)")
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(Palette.textMuted)
                        .frame(width: 36, alignment: .leading)
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        Text(name).font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.textPrimary)
                        let own = tags.members[memberIndex]
                        if !own.activity.isEmpty { TagBadges(tags: own.activity) }
                        let metrics = memberMetrics(member, slot: slot, definition: definition)
                        if !metrics.isEmpty {
                            FlowLayout(spacing: Metric.spacing("lg"), lineSpacing: 4, alignment: .bottom) {
                                ForEach(Array(metrics.enumerated()), id: \.offset) { _, metric in
                                    (Text("\(metric.label):").foregroundStyle(Palette.textMuted) + Text(" ")
                                        + Text(metric.value).bold().foregroundStyle(Palette.textSecondary))
                                        .font(Metric.font("2xs"))
                                }
                            }
                        }
                        if !own.set.isEmpty { TagBadges(tags: own.set) }
                    }
                }
            }
        }
        .padding(.bottom, last ? 0 : 7)
        .overlay(alignment: .bottom) {
            if !last { SummaryRail.Line().stroke(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1) }
        }
    }

    /// The member's own values, else its set's or instance's (getMemberMetrics, getMetricDisplay).
    private func memberMetrics(_ member: JSONValue, slot: JSONValue?, definition: JSONValue?) -> [(label: String, value: String)] {
        var metrics = member["metrics"]?.array ?? []
        if metrics.isEmpty {
            let instanceId = member["activity_instance_id"]?.string ?? slot?["activity_instance_id"]?.string
            let instance = instances.first { $0["id"]?.string == instanceId }
            if let setId = member["activity_set_id"]?.string {
                metrics = instance?["sets"]?.array?.first { $0["id"]?.string == setId }?["metrics"]?.array ?? []
            } else {
                metrics = instance?["metrics"]?.array ?? instance?["metric_values"]?.array ?? []
            }
        }
        return metrics.compactMap { metric in
            let id = metric["metric_id"]?.string ?? metric["metric_definition_id"]?.string
            let info = (definition?["metric_definitions"]?.array ?? []).first { $0["id"]?.string == id }
            let split = (definition?["split_definitions"]?.array ?? []).first { $0["id"]?.string == metric["split_id"]?.string }
            let name = metric["name"]?.string ?? info?["name"]?.string ?? ""
            let splitName = metric["split_name"]?.string ?? split?["name"]?.string ?? ""
            let value = ProgressAggregations.display(metric["value"])
            guard !name.isEmpty, !value.isEmpty else { return nil }
            let unit = metric["unit"]?.string ?? info?["unit"]?.string ?? ""
            return (splitName.isEmpty ? name : "\(splitName) - \(name)", unit.isEmpty ? value : "\(value) \(unit)")
        }
    }
}
