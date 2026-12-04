import FractalAPI
import Foundation

/// client/src/utils/smartHelpers.js: whether a goal is SMART (specific, measurable, achievable, reviewed,
/// time-bound). The server's `is_smart` when it sent one (on the goal or its attributes), else its
/// `smart_status`, else worked out from the goal as the web does.
public enum SmartGoals {
    public struct Status: Equatable, Sendable {
        public var specific, measurable, achievable, reviewed, timeBound: Bool

        public var all: Bool { specific && measurable && achievable && reviewed && timeBound }
    }

    /// isSMART.
    public static func isSmart(_ goal: JSONValue?, today: String = today()) -> Bool {
        guard let goal else { return false }
        if let server = goal["is_smart"]?.bool ?? goal["attributes"]?["is_smart"]?.bool { return server }
        return status(goal, today: today).all
    }

    /// calculateSMARTStatus.
    public static func status(_ goal: JSONValue?, today: String = today()) -> Status {
        guard let goal else { return Status(specific: false, measurable: false, achievable: false, reviewed: false, timeBound: false) }
        let attrs = goal["attributes"].flatMap { $0.object == nil ? nil : $0 } ?? goal
        let field = { (name: String) -> JSONValue? in
            for value in [attrs[name], goal[name]] { if let value, !value.isNull { return value } }
            return nil
        }
        if let server = field("smart_status"), server.object != nil {
            return Status(specific: server["specific"]?.bool ?? false, measurable: server["measurable"]?.bool ?? false,
                          achievable: server["achievable"]?.bool ?? false,
                          // Older published landing snapshots still say `relevant`.
                          reviewed: server["reviewed"]?.bool ?? server["relevant"]?.bool ?? false,
                          timeBound: server["time_bound"]?.bool ?? false)
        }
        let description = field("description")?.string ?? ""
        let condition = goal["completion_condition"]?.string ?? attrs["completion_condition"]?.string ?? "manual"
        let tracks = field("track_activities")?.bool ?? true
        let activities = field("associated_activity_ids")?.array ?? []
        return Status(
            specific: !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || condition == "activity_threshold",
            measurable: !tracks || condition != "manual",
            achievable: !tracks || !activities.isEmpty || condition == "children",
            reviewed: reviewed(goal, attrs: attrs, today: today),
            timeBound: field("deadline")?.string.map { !$0.isEmpty } ?? false)
    }

    /// isReviewed: reviews on, with a cadence, and none due. Levels that don't review goals, and paused goals,
    /// count as met.
    static func reviewed(_ goal: JSONValue, attrs: JSONValue, today: String) -> Bool {
        let review = goal["review"].flatMap { $0.isNull ? nil : $0 } ?? attrs["review"].flatMap { $0.isNull ? nil : $0 }
        let due = review?["next_review_on"]?.string.map { String($0.prefix(10)) <= today } ?? false
        let level = goal["review_level"].flatMap { $0.isNull ? nil : $0 } ?? attrs["review_level"].flatMap { $0.isNull ? nil : $0 }
        if let level {
            if level["uses_reviews"]?.bool != true { return true }
            if goal["review_disabled"]?.bool ?? attrs["review_disabled"]?.bool ?? false { return false }
            let cadence = goal["review_cadence_value"]?.number ?? attrs["review_cadence_value"]?.number ?? level["review_cadence_value"]?.number
            if (cadence ?? 0) == 0 { return false }
            return !due
        }
        guard let review else { return true }
        let status = review["status"]?.string
        if status == "complete" { return true }
        return (status == "upcoming" || status == "paused") && !due
    }

    /// localToday: the phone's date as YYYY-MM-DD.
    public static func today(_ date: Date = .now, in zone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
