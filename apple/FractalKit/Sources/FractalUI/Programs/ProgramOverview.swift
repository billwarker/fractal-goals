import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// The calendar pane's program summary: 2×2 headline metrics grid, overlapping events, and blocks slot.
/// @web programs/ProgramOverview
struct ProgramOverview<BlocksContent: View>: View {
    let model: ProgramCalendarModel
    var onEditPeriod: ((JSONValue) -> Void)?
    @ViewBuilder let blocks: BlocksContent
    @Environment(AppModel.self) private var app
    @State private var metricsRead: CachedRead?

    private var activeMetrics: JSONValue? { model.metrics ?? metricsRead?.value }

    private var headlineMetrics: (consistencyLabel: String, consistencyValue: String, goalsValue: String, streakValue: String, progressValue: String) {
        if let m = activeMetrics {
            let mode = m["consistency"]?["mode"]?.string
            let cLabel = mode == "density" ? "ACTIVE-DAY DENSITY" : "CONSISTENCY"
            let cRate = m["consistency"]?["rate"]?.number
            let cVal = cRate.map { "\(Int(round($0 * 100)))%" } ?? "—"
            let gDone = Int(m["outcomes"]?["goals_completed_in_window"]?.number ?? 0)
            let gTotal = Int(m["outcomes"]?["goals_in_scope"]?.number ?? 0)
            let streak = Int(m["consistency"]?["current_streak"]?.number ?? 0)
            let pRate = m["program"]?["progress"]?["rate"]?.number
            let pVal = pRate.map { "\(Int(round($0 * 100)))%" } ?? "—"
            return (cLabel, cVal, "\(gDone) / \(gTotal)", "\(streak) \(streak == 1 ? "day" : "days")", pVal)
        }
        let statuses = model.weeks.flatMap { $0 }.map { model.status(on: $0.date) }
        let done = statuses.filter { $0 == .complete }.count
        let total = done + statuses.filter { $0 == .missed }.count
        let pct = total > 0 ? "\(Int(round(Double(done) / Double(total) * 100)))%" : "—"
        let allGoals = model.programGoalRows(includeCompleted: true)
        let doneGoals = allGoals.filter { $0.goal["completed"]?.bool == true }.count
        return ("CONSISTENCY", pct, "\(doneGoals) / \(allGoals.count)", "0 days", "—")
    }

    var body: some View {
        let programId = model.displayProgram?["id"]?.string
        Group {
            if activeMetrics == nil, let read = metricsRead, read.loading {
                FGLoadingState(label: "Loading program overview…")
            } else if activeMetrics == nil, metricsRead?.failure != nil {
                FGText("Program overview could not be loaded. Try again shortly.", size: .sm, tone: .muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                loadedOverview
            }
        }
        .task(id: programId) {
            guard let programId, model.metrics == nil else { return }
            let read = CachedRead(
                app: app,
                path: "\(model.rootId)/programs/\(programId)/metrics",
                query: ["timezone": model.timeZone.identifier]
            )
            metricsRead = read
            await read.load()
        }
    }

    private var loadedOverview: some View {
        let m = headlineMetrics
        let periods = activeMetrics?["periods"]?.array ?? []
        let restDays = Int(activeMetrics?["consistency"]?["period_rest_days"]?.number ?? 0)

        return VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            VStack(spacing: ProgramsWeb.none) {
                HStack(spacing: ProgramsWeb.none) {
                    statCell(m.consistencyLabel, m.consistencyValue)
                    Rectangle().fill(Palette.border).frame(width: ProgramsWeb.hairline)
                    statCell("GOALS COMPLETED", m.goalsValue)
                }
                Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline)
                HStack(spacing: ProgramsWeb.none) {
                    statCell("CURRENT STREAK", m.streakValue)
                    Rectangle().fill(Palette.border).frame(width: ProgramsWeb.hairline)
                    statCell("PROGRAM PROGRESS", m.progressValue)
                }
            }
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Program metrics")

            if !periods.isEmpty || restDays > 0 {
                VStack(alignment: .leading, spacing: ProgramsWeb.sectionGap) {
                    FGText("Events", size: .md, weight: .semibold)
                        .accessibilityAddTraits(.isHeader)
                    if restDays > 0 {
                        FGText(
                            "\(restDays) \(restDays == 1 ? "day" : "days") protected by events; they don’t count against consistency or break your streak.",
                            size: .xs,
                            tone: .secondary
                        )
                    }
                    VStack(spacing: Metric.spacing("xs")) {
                        ForEach(Array(periods.enumerated()), id: \.offset) { _, period in
                            periodRow(period)
                        }
                    }
                }
            }

            blocks
        }
    }

    private func statCell(_ label: String, _ value: String) -> some View {
        // .stats dt (10px, 700, muted) over dd (18px, 800, 5px above), 12px in: the nearest text sizes, 11 and 18.
        VStack(alignment: .leading, spacing: ProgramsWeb.statGap) {
            FGText(label, size: .xxs, tone: .muted, weight: .bold)
                .tracking(ProgramsWeb.statLabelTracking)
            FGText(value, size: .xl, weight: .bold).monospacedDigit()
        }
        .padding(ProgramsWeb.statPad)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func periodRow(_ period: JSONValue) -> some View {
        let name = period["name"]?.string ?? "Event"
        let start = String((period["start_date"]?.string ?? "").prefix(10))
        let end = String((period["end_date"]?.string ?? "").prefix(10))
        let protects = period["protects_streaks"]?.bool != false
        let content = VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
            HStack(spacing: Metric.spacing("sm")) {
                FGText(name, size: .sm, weight: .semibold)
                Spacer(minLength: ProgramsWeb.none)
                FGText("\(model.shortDate(start)) – \(model.shortDate(end))", size: .xs, tone: .muted)
            }
            if !protects {
                FGText("Not protecting streaks", size: .xxs, tone: .muted)
            }
        }
        .padding(Metric.spacing("sm"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))

        if let onEditPeriod {
            Button { onEditPeriod(period) } label: { content }
                .buttonStyle(BareButtonStyle())
                .accessibilityLabel("Edit event \(name)")
        } else {
            content
        }
    }
}
