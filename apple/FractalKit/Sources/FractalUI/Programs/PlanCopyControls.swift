import FractalDesign
import SwiftUI

/// "Copy from <date>" / "Copied from <date>" button for copying a session plan between compared days.
/// @web programs/days/PlanCopyControls
struct PlanCopyControls: View {
    enum FromSide { case left, right }

    let dateLabel: String
    var fromSide: FromSide = .left
    var allowed: Bool = true
    var disabled: Bool = false
    var copied: Bool = false
    var skippedCount: Int = 0
    let onCopy: () -> Void

    var body: some View {
        let verb = copied ? "Copied from" : "Copy from"
        let baseLabel = fromSide == .left ? "← \(verb) \(dateLabel)" : "\(verb) \(dateLabel) →"
        let fullLabel = skippedCount > 0 ? "\(baseLabel) · \(skippedCount) not copied" : baseLabel

        Button(fullLabel, action: onCopy)
            .buttonStyle(.fg(.secondary, size: .sm))
            .disabled(!allowed || disabled)
    }
}
