import FractalAPI
import Foundation

/// How a plan and its subscription read: client/src/utils/billingPlan.js `describePlan`, checked against
/// tests/fixtures/billing_plan_cases.json. The iPhone shows the plan's state only: buying and managing it
/// here would have to go through Apple.
public struct BillingPlan: Equatable, Sendable {
    public let title: String
    public let description: String
    public let needsPayment: Bool

    public init(_ plan: JSONValue, formatDate: (String) -> String) {
        let tier = plan["tier"]?.string ?? "free"
        let subscription = plan["subscription"]
        let status = subscription?["status"]?.string ?? "none"
        title = "\(tier.prefix(1).uppercased())\(tier.dropFirst()) plan"
        needsPayment = ["past_due", "unpaid"].contains(status)
        switch status {
        case "active", "trialing":
            if let endsAt = subscription?["ends_at"]?.string {
                description = "Ends \(formatDate(endsAt)). Your account then moves to Free, and nothing is deleted."
            } else {
                let renews = subscription?["period_end"]?.string.map { "Renews \(formatDate($0))" }
                let billed = ["month": "billed monthly", "year": "billed yearly"][subscription?["interval"]?.string ?? ""]
                description = [renews, billed].compactMap { $0 }.joined(separator: " · ")
            }
        case "past_due": description = "Your last payment didn’t go through. You keep full access while it’s retried."
        case "unpaid": description = "Paid access stopped because a payment didn’t go through."
        case "paused": description = "Your subscription is paused, so paid access has stopped."
        case "canceled": description = "Your subscription has ended. Nothing was deleted."
        default: description = "Subscription: \(status.replacingOccurrences(of: "_", with: " "))"
        }
    }
}
