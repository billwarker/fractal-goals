import FractalDesign
import FractalDomain
import SwiftUI

/// A goal's due date as inline text, "Due: 2.4mo": green while there's time, amber within a week, red once
/// overdue (goalDueFormat.js's tones). Without a due date, `emptyLabel` muted and italic, or nothing.
/// @web goals/GoalDueText
struct GoalDueText: View {
    let deadline: String?
    let today: String
    var emptyLabel: String?

    var body: some View {
        if let due = GoalTiming.due(deadline: deadline, today: today) {
            Text("Due: \(due.label)")
                .fontWeight(.semibold).monospacedDigit()
                .foregroundStyle(Self.color(due.tone))
                .accessibilityLabel(due.description)
        } else if let emptyLabel {
            Text(emptyLabel).italic().foregroundStyle(Palette.textMuted)
        }
    }

    /// GoalDueText.module.css: success, warning, danger.
    static func color(_ tone: GoalTiming.Tone) -> ThemeColor {
        switch tone {
        case .overdue: Palette.danger
        case .soon: Palette.warning
        case .normal: Palette.success
        }
    }
}
