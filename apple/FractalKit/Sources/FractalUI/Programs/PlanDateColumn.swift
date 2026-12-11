import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// Date selector column for a program day: bucket rows, occurrence strip, optional compare column, and session plans.
/// @web programs/days/PlanDateColumn
struct PlanDateColumn: View {
    let model: ProgramCalendarModel
    let day: JSONValue
    let dates: [String]
    @Binding var path: [Route]
    @Binding var planDate: String?
    @Binding var compareDate: String?

    @State private var showingComparePicker = false

    var body: some View {
        let chosen = planDate.flatMap { dates.contains($0) ? $0 : nil } ?? dates.first { $0 >= model.today } ?? dates.last ?? ""
        let buckets = model.dayBuckets(dates: dates)

        // ProgramDaysView's announcement: which date's plans show, said when it changes (aria-live).
        let shown = [chosen] + (model.compareDays && compareDate != nil && compareDate != chosen ? [compareDate ?? ""] : [])
        let announcement = chosen.isEmpty ? "" : "Showing plans for \(shown.map(model.weekdayDate).joined(separator: " and "))"

        VStack(alignment: .leading, spacing: ProgramsWeb.sectionGap) {
            PlanBucketRows(buckets: buckets, chosen: chosen, planDate: $planDate,
                           done: { $0.filter { model.status(on: $0) == .complete }.count }, shortDate: model.shortDate)
            PlanOccurrenceStrip(model: model, dates: dates, chosen: chosen, planDate: $planDate, dayId: day["id"]?.string)

            if let programId = model.displayProgram?["id"]?.string, let dayId = day["id"]?.string, !chosen.isEmpty {
                if model.compareDays, dates.count > 1 {
                    let defaultCompare = dates.last { $0 < chosen } ?? dates.first { $0 != chosen } ?? chosen
                    let cmp = compareDate.flatMap { dates.contains($0) && $0 != chosen ? $0 : nil } ?? defaultCompare
                    let candidates = dates.filter { $0 != chosen }
                    VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                        HStack {
                            FGText("Comparing with", size: .xs, tone: .muted, weight: .semibold)
                            Spacer(minLength: ProgramsWeb.none)
                            Button { showingComparePicker.toggle() } label: {
                                HStack(spacing: Metric.spacing("xs")) {
                                    FGText(model.longDate(cmp), size: .xs, tone: .brand, weight: .semibold)
                                    FGIcon(WebIcons.chevronDown, size: ProgramsWeb.iconSm)
                                        .foregroundStyle(Palette.brand)
                                }
                                .padding(.horizontal, Metric.spacing("sm"))
                                .padding(.vertical, Metric.spacing("xs"))
                                .background(Palette.card, in: RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
                                .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                            }
                            .buttonStyle(BareButtonStyle())
                            .fgDropdown(isPresented: $showingComparePicker, width: ProgramsWeb.dropdownWidth) {
                                FGDropdownMenu {
                                    ForEach(Array(candidates.enumerated()), id: \.element) { idx, candidate in
                                        FGDropdownMenuItem(model.longDate(candidate), first: idx == 0) {
                                            compareDate = candidate
                                            showingComparePicker = false
                                        }
                                    }
                                }
                            }
                        }
                        ProgramDayPlans(model: model, programId: programId, dayId: dayId, date: cmp, availableDates: dates, path: $path)
                    }
                }
                ProgramDayPlans(
                    model: model,
                    programId: programId,
                    dayId: dayId,
                    date: chosen,
                    availableDates: dates,
                    compareFromDate: model.compareDays && dates.count > 1
                        ? (compareDate.flatMap { dates.contains($0) && $0 != chosen ? $0 : nil } ?? dates.last { $0 < chosen } ?? dates.first { $0 != chosen })
                        : nil,
                    path: $path
                )
            }
        }
        // Behind the column, so it takes no room: the visually hidden paragraph the web keeps for screen readers.
        .background(alignment: .topLeading) {
            if !announcement.isEmpty {
                Color.clear.frame(width: ProgramsWeb.hairline, height: ProgramsWeb.hairline)
                    .accessibilityElement()
                    .accessibilityLabel(announcement)
                    .onChange(of: announcement) { _, text in AccessibilityNotification.Announcement(text).post() }
            }
        }
    }
}
