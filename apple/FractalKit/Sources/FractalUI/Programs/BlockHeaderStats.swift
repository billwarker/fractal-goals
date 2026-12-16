import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// A block's results at a glance: status counts row, then Consistency, Goals completed/due, and Longest streak.
/// @web programs/blocks/BlockHeaderStats
struct BlockHeaderStats: View {
    let blockMetric: JSONValue?

    var body: some View {
        let counts = blockMetric?["status_counts"]
        let complete = Int(counts?["complete"]?.number ?? counts?["completed"]?.number ?? 0)
        let missed = Int(counts?["missed"]?.number ?? 0)
        let rest = Int(counts?["rest"]?.number ?? 0)
        let scheduled = Int(counts?["scheduled"]?.number ?? 0)
        let consistency = blockMetric?["consistency"]
        let observed = Int(consistency?["scheduled_days_observed"]?.number ?? 0)
        let met = Int(consistency?["met_days"]?.number ?? 0)
        let consistencyValue = (observed > 0 ? consistency?["rate"]?.number.map { "\(Int(round($0 * 100)))%" } : nil) ?? "—"
        let consistencyDetail = observed > 0 ? "\(met)/\(observed)" : ""
        let goalsDone = Int(blockMetric?["goals"]?["completed"]?.number ?? 0)
        let goalsDue = Int(blockMetric?["goals"]?["due"]?.number ?? 0)
        let streak = Int(blockMetric?["longest_streak"]?.number ?? blockMetric?["consistency"]?["longest_streak"]?.number ?? 0)
        let metricRows: [(String, String, String)] = [
            ("Consistency", consistencyValue, consistencyDetail),
            ("Goals completed/due", "\(goalsDone)/\(goalsDue)", ""),
            ("Longest streak", "\(streak) \(streak == 1 ? "day" : "days")", ""),
        ]

        VStack(alignment: .leading, spacing: ProgramsWeb.sectionGap) {
            HStack(spacing: Metric.spacing("sm")) {
                statusCountItem(.complete, count: complete)
                statusCountItem(.missed, count: missed)
                statusCountItem(.rest, count: rest)
                statusCountItem(.scheduled, count: scheduled)
            }
            VStack(spacing: Metric.spacing("sm")) {
                ForEach(Array(metricRows.enumerated()), id: \.offset) { idx, row in
                    if idx > 0 { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline) }
                    HStack(alignment: .firstTextBaseline, spacing: Metric.spacing("md")) {
                        FGText(row.0, size: .xxs, tone: .secondary, weight: .semibold)
                        Spacer(minLength: ProgramsWeb.none)
                        HStack(alignment: .firstTextBaseline, spacing: ProgramsWeb.toolbarGap) {
                            FGText(row.1, size: .base, tone: .primary, weight: .bold).monospacedDigit()
                            if !row.2.isEmpty {
                                FGText(row.2, size: .xxs, tone: .muted).monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
        .padding(.vertical, Metric.spacing("xs"))
    }

    private func statusCountItem(_ status: ProgramCalendarModel.Status, count: Int) -> some View {
        HStack(spacing: Metric.spacing("xs")) {
            ProgramStatusMark(status: status)
            FGText("\(count)", size: .xs, tone: .secondary, weight: .semibold).monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }
}
