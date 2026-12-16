import FractalDesign
import FractalFeatures
import SwiftUI

/// Calendar | Days mode switcher and Program Options trigger.
/// @web programs/ProgramPageTitle
struct ProgramPageTitle: View {
    let model: ProgramCalendarModel
    let onOpenOptions: () -> Void

    var body: some View {
        HStack(spacing: Metric.spacing("md")) {
            ToggleTabs(
                items: [("calendar", "Calendar"), ("days", "Days")],
                value: Binding(get: { model.showingDays ? "days" : "calendar" }, set: { model.showingDays = $0 == "days" }),
                size: .header
            )
            Button(action: onOpenOptions) {
                FGText("Program Options", size: .md, weight: .medium)
                    .lineLimit(1)
                    .padding(.horizontal, Metric.spacing("md"))
                    .frame(minHeight: ProgramsWeb.touchTarget)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
            }
            .buttonStyle(BareButtonStyle())
        }
        .padding(.horizontal, Metric.spacing("md"))
        .padding(.vertical, Metric.spacing("md"))
        .background(Palette.appBackground)
    }
}
