import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// The session that completed a program day's template, in the plan card's layout: the session's own sections
/// with each activity's logged sets, each circuit's logged rounds and how long they took, read-only.
/// @web programs/days/CompletedSessionCard
struct CompletedSessionCard: View {
    let model: ProgramCalendarModel
    let sessionId: String
    let template: JSONValue
    @Binding var path: [Route]
    @State private var read: CachedRead?
    @State private var tagCatalog: CachedRead?

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            if let session = read?.value {
                CompletedSessionHeader(rootId: model.rootId, session: session, template: template, path: $path)
                let sections = LoggedSessionPlan.sections(session)
                if sections.isEmpty { FGText("No activities were recorded in this session.", size: .xs, tone: .muted) }
                ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
                    let items = section["items"]?.array ?? []
                    VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                        PlanSectionTitle(name: section["name"]?.string ?? "Section \(index + 1)")
                        if items.isEmpty { FGText("No activities in this section.", size: .xs, tone: .muted) }
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in itemView(item) }
                    }
                    .padding(.top, Metric.spacing("xs"))
                }
            } else if read?.settled == true {
                FGText("The session could not be loaded.", size: .xs, tone: .muted)
                Button("Retry") { Task { await read?.load() } }.buttonStyle(.fg(.secondary, size: .sm))
            } else {
                FGLoadingState(label: "Loading session…", variant: .inline)
            }
        }
        .padding(Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(template["name"]?.string ?? "Session") session")
        .task(id: sessionId) {
            let session = model.makeLoggedSession(sessionId), tags = model.makeTagCatalog()
            read = session
            tagCatalog = tags
            async let loadedTags: Void = tags.load()
            await session.load()
            await loadedTags
        }
    }

    private func itemView(_ item: JSONValue) -> some View {
        let isCircuit = item["type"]?.string == "circuit"
        let definitionId = item["activity_definition_id"]?.string
        let definition = isCircuit ? nil : model.activities.first { $0["id"]?.string == definitionId }
        let prescription = item["prescription"].present
        let tagIds = (prescription?["tags"]?.array ?? []).compactMap(\.string)
        let empty = isCircuit ? (prescription?["rounds"]?.array ?? []).isEmpty : definition != nil && prescription == nil

        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            PlanItemHeading(name: item["name"]?.string ?? definition?["name"]?.string ?? "Activity", isCircuit: isCircuit)
            if empty {
                FGText(isCircuit ? "No rounds logged." : "No values logged.", size: .xs, tone: .muted)
            } else {
                if !tagIds.isEmpty {
                    PlanTagEditor(catalog: tagCatalog?.value, selectedTagIds: tagIds, editable: false) { _ in }
                }
                PrescriptionInlineEditor(isCircuit: isCircuit, definition: definition, circuit: isCircuit ? item : nil,
                                         activities: isCircuit ? slotDefinitions(item) : [], prescription: prescription,
                                         tagCatalog: tagCatalog?.value, readOnly: true, showNoteField: false,
                                         valueKind: "logged") { _ in }
            }
        }
        .planItemBox()
    }

    /// Each slot's activity as it is now, or as the run recorded it once the activity is gone.
    private func slotDefinitions(_ circuit: JSONValue) -> [JSONValue] {
        (circuit["slots"]?.array ?? []).compactMap { slot in
            model.activities.first { $0["id"] == slot["activity_definition_id"] } ?? slot["definition"]
        }
    }
}
