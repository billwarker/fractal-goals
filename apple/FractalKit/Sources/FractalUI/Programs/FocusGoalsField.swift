import FractalAPI
import FractalDesign
import SwiftUI

/// A goal-focus picker summary row for program days and blocks: selected count/names + Choose/Change button.
/// @web programs/FocusGoalsField
struct FocusGoalsField: View {
    let label: String
    let goals: [JSONValue]
    let selectedGoalIds: [String]
    var required: Bool = true
    var hint: String = ""
    var error: String = ""
    var emptyMessage: String = "No goals available to focus on."
    let onChoose: () -> Void

    private var selectedNames: [String] {
        let byId = Dictionary(uniqueKeysWithValues: goals.compactMap { g -> (String, String)? in
            guard let id = g["id"]?.string, let name = g["name"]?.string else { return nil }
            return (id, name)
        })
        return selectedGoalIds.compactMap { byId[$0] }
    }

    var body: some View {
        let names = selectedNames
        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            FGText("\(label)\(required ? " *" : "")", size: .xs, tone: .secondary, weight: .semibold)
            HStack(spacing: Metric.spacing("md")) {
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    FGText(names.isEmpty ? "None selected" : "\(names.count) selected", size: .sm, weight: .bold)
                    FGText(summaryText(names: names), size: .xs, tone: .muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(names.isEmpty ? "Choose goals" : "Change", action: onChoose)
                    .buttonStyle(.fg(.secondary))
                    .disabled(goals.isEmpty)
            }
            .padding(Metric.spacing("md"))
            .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
            if !hint.isEmpty {
                FGText(hint, size: .xs, tone: .muted)
            }
            if !error.isEmpty {
                FGText(error, size: .sm, tone: .danger)
            }
        }
    }

    private func summaryText(names: [String]) -> String {
        if names.isEmpty {
            return goals.isEmpty ? emptyMessage : "Choose the goals this period serves"
        }
        let head = names.prefix(3).joined(separator: ", ")
        return names.count > 3 ? "\(head) +\(names.count - 3) more" : head
    }
}
