import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// A card for each kind of goal the calendar marks on this date: due, completed, and up for review
/// (DayGoalCards in components/programs/ProgramDayPane.jsx).
struct ProgramDayGoalCards: View {
    let model: ProgramCalendarModel
    let date: String
    @Binding var path: [Route]
    @Environment(\.colorScheme) private var scheme
    @Environment(AppModel.self) private var app

    var body: some View {
        let groups = model.dayGoals(on: date)
        let arrived = date <= model.today
        card("Goals due", groups.due) { goal in
            GoalDueText(deadline: GoalDetailModel.field(goal, "deadline")?.string, today: model.today)
                .specText(ComponentSpecs.named("text.xs").root)
        }
        card("Goals completed", groups.completed) { _ in FGText("Completed", size: .xs, tone: .success) }
        card("Goal reviews", groups.reviews, reviewable: arrived) { _ in
            FGText(arrived ? "Review due" : "Review on \(GoalTiming.formatDueDate(date, today: model.today))", size: .xs, tone: .muted)
        }
    }

    @ViewBuilder
    private func card<Meta: View>(_ title: String, _ goals: [JSONValue], reviewable: Bool = false,
                                  @ViewBuilder meta: @escaping (JSONValue) -> Meta) -> some View {
        if !goals.isEmpty {
            let shape = RoundedRectangle(cornerRadius: Metric.radius("md"))
            VStack(alignment: .leading, spacing: WebCSS.ProgramSidePane.card.gap) {
                FGText(title, size: .lg, weight: .bold).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: WebCSS.ProgramSidePane.dayGoalList.gap) {
                    ForEach(Array(goals.enumerated()), id: \.offset) { _, goal in row(goal, reviewable: reviewable, meta: meta(goal)) }
                }
            }
            .padding(WebCSS.ProgramSidePane.card.padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: shape)
            .overlay(shape.strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(title) on this date")
        }
    }

    private func row(_ goal: JSONValue, reviewable: Bool, meta: some View) -> some View {
        let name = goal["name"]?.string ?? "Goal"
        return HStack(spacing: WebCSS.ProgramSidePane.dayGoalRow.gap) {
            Button { open(goal) } label: {
                HStack(alignment: .top, spacing: WebCSS.ProgramSidePane.dayGoal.gap) {
                    icon(goal)
                    VStack(alignment: .leading, spacing: WebCSS.ProgramSidePane.dayGoalText.gap) {
                        FGText(name, size: .md, weight: .medium)
                            .multilineTextAlignment(.leading)
                        meta
                    }
                    Spacer(minLength: ProgramsWeb.none)
                }
                .padding(WebCSS.ProgramSidePane.dayGoal.padding)
                .contentShape(Rectangle())
            }
            .buttonStyle(BareButtonStyle())
            if reviewable {
                Button("Review") { open(goal, review: true) }
                    .buttonStyle(.fg(.primary, size: .sm, minHeight: ProgramsWeb.touchTarget))
                    .fixedSize()
                    .accessibilityLabel("Review \(name)")
            }
        }
    }

    private func icon(_ goal: JSONValue) -> some View {
        let dark = scheme == .dark
        let levels = app.goalLevels(rootId: model.rootId)
        let done = GoalDetailModel.field(goal, "completed")?.bool == true
        return GoalIcon(shape: levels.icon(for: goal),
                        color: Color(hex: done ? levels.completedColor(dark: dark) : levels.color(for: goal, dark: dark)),
                        secondaryColor: Color(hex: done ? levels.completedSecondaryColor(dark: dark) : levels.secondaryColor(for: goal, dark: dark)),
                        isSmart: SmartGoals.isSmart(goal), size: ProgramsWeb.checkSize)
            .frame(width: ProgramsWeb.checkSize, height: ProgramsWeb.checkSize)
            .padding(.top, Metric.spacing("2xs"))
    }

    private func open(_ goal: JSONValue, review: Bool = false) {
        guard let id = goal["id"]?.string else { return }
        path.append(.goal(rootId: model.rootId, goalId: id, startReview: review))
    }
}
