import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// Header for a completed session card in the Days tab: clickable template badge + completion check badge.
/// @web programs/days/CompletedSessionHeader
struct CompletedSessionHeader: View {
    let rootId: String
    let session: JSONValue
    let template: JSONValue
    @Binding var path: [Route]

    var body: some View {
        let name = session["name"]?.string ?? template["name"]?.string ?? "Session"
        let color = template["color"]?.string
            ?? template["template_color"]?.string
            ?? SessionCardContent.templateColor(session)
        let completed = session["completed"]?.bool ?? session["attributes"]?["completed"]?.bool ?? false

        HStack(spacing: Metric.spacing("sm")) {
            Button {
                if let id = session["id"]?.string {
                    swapPage { path.append(.session(rootId: rootId, sessionId: id)) }
                }
            } label: {
                FeedTemplateBadge(name: name, color: color)
            }
            .buttonStyle(BareButtonStyle())
            if completed {
                CompletionCheckBadge(checked: true, label: "Completed session")
            }
            Spacer(minLength: ProgramsWeb.none)
        }
    }
}
