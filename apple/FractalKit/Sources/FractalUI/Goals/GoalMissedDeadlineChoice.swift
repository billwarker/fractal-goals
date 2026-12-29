import FractalDesign
import FractalFeatures
import SwiftUI

/// What a review of a missed deadline decides: keep the deadline, move it (with the usual soft warnings), or break
/// the goal into child goals where it can have them.
/// @web goalDetail/GoalMissedDeadlineChoice
struct GoalMissedDeadlineChoice: View {
    enum Choice { case keep, move, children }

    struct Value: Equatable {
        var choice = Choice.keep
        var deadline = ""

        /// A new deadline already past would be missed again at once.
        func needsDate(today: String) -> Bool { choice == .move && deadline < today }
    }

    let model: GoalDetailModel
    @Binding var value: Value

    var body: some View {
        VStack(alignment: .leading, spacing: WebCSS.GoalMissedDeadlineChoice.choice.gap) {
            FGText("What’s next for this goal?", size: .sm, weight: .semibold)
                .padding(.bottom, WebCSS.GoalMissedDeadlineChoice.legend.marginBottom)
            option(.keep, "Keep the deadline")
            option(.move, "Move the deadline")
            if value.choice == .move { dateField }
            if model.canAddChild { option(.children, "Break into child goals", note: "Add the first one after saving this review.") }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What’s next for this goal?")
    }

    private func option(_ choice: Choice, _ title: String, note: String? = nil) -> some View {
        Toggle(isOn: Binding(get: { value.choice == choice }, set: { if $0 { value.choice = choice } })) {
            VStack(alignment: .leading, spacing: ProgramsWeb.none) {
                FGText(title, size: .sm)
                if let note { FGText(note, size: .xs, tone: .muted) }
            }
            .frame(maxWidth: .infinity, minHeight: WebCSS.GoalMissedDeadlineChoice.option.minHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .toggleStyle(.fgRadio)
    }

    private var dateField: some View {
        let today = model.reviewToday
        return VStack(alignment: .leading, spacing: WebCSS.GoalMissedDeadlineChoice.date.gap) {
            FGDateField(day: $value.deadline, earliest: today, spokenLabel: "New deadline")
            if !value.deadline.isEmpty && value.needsDate(today: today) {
                FGText("Choose today or a later date.", size: .xs, tone: .danger)
            } else {
                ForEach(value.deadline.isEmpty ? [] : model.deadlineWarnings(movingTo: value.deadline), id: \.self) { warning in
                    FGText(warning, size: .xs, ink: AnyShapeStyle(ColorMix("color-brand-warning", 70, "color-text-primary")))
                }
            }
        }
        .padding(.leading, WebCSS.GoalMissedDeadlineChoice.date.marginLeft)
        .padding(.bottom, WebCSS.GoalMissedDeadlineChoice.date.marginBottom)
    }
}
