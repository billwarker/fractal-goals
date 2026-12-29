import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// Read-only card showing a completed session's logged sections and activities in the Days tab.
/// @web programs/days/CompletedSessionCard
struct CompletedSessionCard: View {
    let rootId: String
    let session: JSONValue
    let template: JSONValue
    @Binding var path: [Route]

    var body: some View {
        let sections = session["attributes"]?["session_data"]?["sections"]?.array
            ?? session["session_data"]?["sections"]?.array
            ?? []

        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            CompletedSessionHeader(rootId: rootId, session: session, template: template, path: $path)
            if sections.isEmpty {
                FGText("No activities were recorded in this session.", size: .xs, tone: .muted)
            } else {
                ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                    let sectionName = section["name"]?.string ?? "Section"
                    let items = section["activities"]?.array ?? section["items"]?.array ?? []
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        FGText(sectionName, size: .xs, tone: .secondary, weight: .semibold)
                        if items.isEmpty {
                            FGText("No activities in this section.", size: .xs, tone: .muted)
                        } else {
                            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                                let itemName = item["name"]?.string ?? item["activity_name"]?.string ?? "Activity"
                                let setsCount = item["sets"]?.array?.count ?? 0
                                let logged = [setsCount > 0 ? "\(setsCount) \(setsCount == 1 ? "set" : "sets")" : "",
                                              Prescription.durationText(item["duration_seconds"]?.number)].filter { !$0.isEmpty }
                                HStack(spacing: Metric.spacing("sm")) {
                                    FGText(itemName, size: .sm, weight: .medium)
                                    Spacer(minLength: ProgramsWeb.none)
                                    if !logged.isEmpty {
                                        FGText(logged.joined(separator: " · "), size: .xs, tone: .muted)
                                    }
                                }
                                .padding(.vertical, Metric.spacing("xs"))
                                .padding(.horizontal, Metric.spacing("sm"))
                                .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            }
                        }
                    }
                }
            }
        }
        .padding(Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(template["name"]?.string ?? "Session") session")
    }
}
