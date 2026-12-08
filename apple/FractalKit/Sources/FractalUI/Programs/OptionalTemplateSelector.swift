import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// Groups unloaded optional session templates into a single card with "Add to day" buttons.
/// @web programs/days/OptionalTemplateSelector
struct OptionalTemplateSelector: View {
    let entries: [JSONValue]
    let onLoad: (String) -> Void

    var body: some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                HStack(spacing: Metric.spacing("sm")) {
                    FGText("Optional sessions", size: .md, weight: .semibold)
                        .accessibilityAddTraits(.isHeader)
                    FGText("\(entries.count)", size: .xs, tone: .muted)
                    Spacer()
                }
                FGText("Add the ones you plan to do on this day.", size: .xs, tone: .muted)
                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                    let templateId = entry["template"]?["id"]?.string ?? ""
                    let templateName = entry["template"]?["name"]?.string ?? "Session"
                    let templateHex = entry["template"]?["color"]?.string
                        ?? entry["template"]?["template_color"]?.string
                        ?? SessionTime.defaultTemplateColor
                    let sections = entry["sections"]?.array ?? []
                    Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline)
                    HStack(alignment: .center, spacing: Metric.spacing("md")) {
                        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                            FeedTemplateBadge(name: templateName, color: templateHex)
                            FGText(describeSections(sections), size: .xs, tone: .muted)
                        }
                        Spacer(minLength: Metric.spacing("sm"))
                        Button("Add to day") { onLoad(templateId) }
                            .buttonStyle(.fg(.secondary, size: .sm))
                            .accessibilityLabel("Add \(templateName) to this day")
                    }
                    .padding(.vertical, Metric.spacing("2xs"))
                }
            }
            .padding(Metric.spacing("md"))
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
        }
    }

    private func describeSections(_ sections: [JSONValue]) -> String {
        let sectionCount = sections.count
        let itemCount = sections.reduce(0) { $0 + ($1["items"]?.array?.count ?? 0) }
        let items = "\(itemCount) \(itemCount == 1 ? "activity" : "activities")"
        return sectionCount > 1 ? "\(items) across \(sectionCount) sections" : items
    }
}
