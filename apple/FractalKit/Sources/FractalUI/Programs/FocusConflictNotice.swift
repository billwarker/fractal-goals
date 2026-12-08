import FractalDesign
import SwiftUI

/// Lists the block or day goals a narrower focus would strand (409 from the server)
/// and confirms saving with pruning.
/// @web programs/FocusConflictNotice
struct FocusConflictNotice: View {
    let message: String
    let conflictLines: [String]
    let hiddenCount: Int
    var isSaving: Bool = false
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            FGText(message, size: .sm)
            if !conflictLines.isEmpty {
                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                    ForEach(conflictLines, id: \.self) { line in
                        FGText("• \(line)", size: .sm, tone: .secondary)
                    }
                }
                .padding(.leading, Metric.spacing("md"))
            }
            if hiddenCount > 0 {
                FGText("and \(hiddenCount) more", size: .sm, tone: .secondary)
            }
            Button("Remove these goals and save", action: onConfirm)
                .buttonStyle(.fg(.danger, size: .sm))
                .disabled(isSaving)
        }
        .padding(.vertical, Metric.spacing("sm"))
        .padding(.horizontal, Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.danger, lineWidth: ProgramsWeb.hairline))
        .accessibilityElement(children: .contain)
    }
}
