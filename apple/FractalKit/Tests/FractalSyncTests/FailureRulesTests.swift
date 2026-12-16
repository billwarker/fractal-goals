import FractalAPI
import Foundation
import Testing
@testable import FractalSync

@Suite("Failure rules shared with the web outbox")
struct FailureRulesTests {
    @Test func everySharedCaseIsHandledAsTheWebHandlesIt() throws {
        let entries = try cases("outbox_failure_cases.json")
        #expect(entries.count > 10)
        for entry in entries {
            let name = entry["name"] as! String
            let error: APIError
            if let response = entry["response"] as? [String: Any] {
                let status = (response["status"] as! NSNumber).intValue
                error = APIError(status: status, code: response["code"] as? String,
                                 message: response["error"] as? String ?? "Request failed",
                                 method: response["method"] as! String, path: response["url"] as! String)
            } else {
                error = APIError(status: nil, message: "The Internet connection appears to be offline.", method: "put",
                                 path: "/r/goals/g")
            }
            #expect(FailureRules.verdict(error).rawValue == entry["verdict"] as? String, "\(name)")
            #expect(FailureRules.isOpSpecific(error) == entry["op_specific"] as? Bool, "\(name)")
            #expect(FailureRules.countsTowardGivingUp(error) == entry["counts"] as? Bool, "\(name)")
        }
    }

    @Test func aChangeTheServerKeepsFailingIsGivenUpOnlyAfterBothLimits() {
        let error = APIError(status: 500, message: "Boom", method: "put", path: "r/goals/g")
        let start = Date(timeIntervalSince1970: 0)
        let early = FailureRules.planRetry(attempts: 9, serverFailures: 9, firstServerFailureAt: start, error: error,
                                           verdict: .retry, now: start.addingTimeInterval(60), random: { 0.5 })
        #expect(!early.giveUp)
        let late = FailureRules.planRetry(attempts: 9, serverFailures: 4, firstServerFailureAt: start, error: error,
                                          verdict: .retry, now: start.addingTimeInterval(11 * 60), random: { 0.5 })
        #expect(late.giveUp)
        let offline = APIError(status: nil, message: "Offline", method: "put", path: "r/goals/g")
        let waiting = FailureRules.planRetry(attempts: 99, serverFailures: 0, firstServerFailureAt: nil, error: offline,
                                             verdict: .retry, now: start.addingTimeInterval(1e7), random: { 0.5 })
        #expect(!waiting.giveUp)
        #expect(waiting.nextAttemptAt.timeIntervalSince(start.addingTimeInterval(1e7)) <= 60)
    }

    @Test func retryAfterIsHonouredWithinReason() {
        let error = APIError(status: 429, message: "Slow down", method: "put", path: "r/goals/g", retryAfter: "20")
        let now = Date(timeIntervalSince1970: 0)
        let retry = FailureRules.planRetry(attempts: 0, serverFailures: 0, firstServerFailureAt: nil, error: error,
                                           verdict: .retry, now: now, random: { 0 })
        #expect(retry.nextAttemptAt == now.addingTimeInterval(20))
        #expect(FailureRules.retryAfter("100000", now: now) == 300)
    }
}
