import FractalAPI
import FractalDesign
import SwiftUI

/// Links to sessions already executed from a day's session plan ("Done: <name>" / "In progress: <name>").
/// @web programs/days/ExecutedPlanSessions
struct ExecutedPlanSessions: View {
    let rootId: String
    let sessions: [JSONValue]
    @Binding var path: [Route]

    var body: some View {
        if !sessions.isEmpty {
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                ForEach(Array(sessions.enumerated()), id: \.offset) { _, session in
                    let completed = session["completed"]?.bool == true
                    let name = session["name"]?.string ?? "Session"
                    Button {
                        if let id = session["id"]?.string {
                            swapPage { path.append(.session(rootId: rootId, sessionId: id)) }
                        }
                    } label: {
                        FGText("\(completed ? "Done" : "In progress"): \(name)", size: .xs, tone: .brand, weight: .medium)
                            .underline()
                    }
                    .buttonStyle(BareButtonStyle())
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Sessions from this plan")
        }
    }
}
