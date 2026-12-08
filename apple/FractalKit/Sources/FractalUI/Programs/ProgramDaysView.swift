import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// The chosen program day, its empty states, and its plan date column.
/// @web programs/days/ProgramDaysView
struct ProgramDaysView: View {
    let model: ProgramCalendarModel
    @Binding var path: [Route]
    var editDay: (JSONValue?) -> Void = { _ in }
    @State private var planDate: String?
    @State private var compareDate: String?

    var body: some View {
        ScrollView {
            VStack(spacing: Metric.spacing("lg")) {
                if let day = model.selectedDay {
                    FGHeading(day["name"]?.string ?? "Program day", level: 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    let dates = model.dates(of: day)
                    if !ProgramCalendarModel.isPlannable(day) {
                        empty("No sessions on this day yet", "Add a session template to this program day to plan it.", "Edit day") { editDay(day) }
                    } else if dates.isEmpty {
                        empty("Not scheduled yet", "Give this day weekdays or specific dates in the program to plan its sessions.", "Edit schedule") { editDay(day) }
                    } else {
                        PlanDateColumn(model: model, day: day, dates: dates, path: $path, planDate: $planDate, compareDate: $compareDate)
                    }
                } else {
                    empty("No program days yet", "Add a day to the program to plan its sessions.", "New program day") { editDay(nil) }
                }
            }
            .padding(Metric.spacing("lg"))
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .gridPaper()
        .clipped()
        .parityRegion("programs-days-main")
    }

    private func empty(_ title: String, _ detail: String, _ action: String, perform: @escaping () -> Void) -> some View {
        VStack(spacing: ProgramsWeb.sectionGap) {
            FGText(title, size: .xl, weight: .semibold)
                .accessibilityAddTraits(.isHeader)
            FGText(detail, size: .base, tone: .secondary).multilineTextAlignment(.center)
            Button(action: perform) {
                FGText(action, size: .base, weight: .medium)
                    .foregroundStyle(.white)
                    .padding(.horizontal, ProgramsWeb.emptyButtonPadH)
                    .frame(minHeight: ProgramsWeb.bulkButtonHeight)
                    .background(Palette.brand, in: RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
            }
            .buttonStyle(BareButtonStyle())
        }
        .padding(.top, Metric.spacing("sm"))
    }
}
