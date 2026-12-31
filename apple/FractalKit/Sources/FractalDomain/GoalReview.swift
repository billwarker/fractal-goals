import Foundation

/// How a goal's review schedule is computed and worded. The server computes it and sends `goal.review`;
/// the app re-checks "due" against the user's today and previews the next review while the cadence is
/// edited. Mirrors client/src/utils/goalReview.js; `nextReviewDate` is checked against
/// tests/fixtures/goal_review_cases.json.
public enum GoalReview {
    public struct Cadence: Sendable, Equatable {
        public var value: Int
        public var unit: String
        public init(value: Int, unit: String) {
            self.value = value
            self.unit = unit
        }
    }

    public static let cadenceUnits = ["days", "weeks", "months", "years"]

    /// A guided review's status choices, in display order (services/goal_review_content.py).
    public static let statuses: [(value: String, label: String)] = [
        ("on_track", "On track"), ("at_risk", "At risk"), ("off_track", "Off track"),
    ]

    /// The guided review's questions, keyed by their `review_data` field.
    public static let prompts: [(key: String, label: String, heading: String)] = [
        ("went_well", "What went well?", "What went well"),
        ("change", "What would you change?", "What to change"),
        ("next_focus", "What will you focus on until the next review?", "Focus until the next review"),
    ]

    /// "every month", "every 3 months".
    public static func describe(_ cadence: Cadence?) -> String {
        guard let cadence, cadence.value != 0, !cadence.unit.isEmpty else { return "" }
        let singular = cadence.unit.hasSuffix("s") ? String(cadence.unit.dropLast()) : cadence.unit
        return cadence.value == 1 ? "every \(singular)" : "every \(cadence.value) \(cadence.unit)"
    }

    /// Due when the next review falls on or before `today` (the user's date).
    public static func isDue(nextReviewOn: String?, today: String) -> Bool {
        guard let next = nextReviewOn, !today.isEmpty else { return false }
        return String(next.prefix(10)) <= today
    }

    /// A deadline is missed from the day after it, until the goal is completed, its deadline moves, or a review is
    /// written after it. A paused goal waits. isDeadlineMissed (client/src/utils/goalReview.js); both are checked
    /// against tests/fixtures/goal_missed_deadline_cases.json. Dates are in the user's timezone.
    public static func isDeadlineMissed(deadline: String?, completed: Bool, paused: Bool, lastReviewedOn: String?, today: String) -> Bool {
        guard let due = GoalDeadlineRules.isoDate(deadline), !today.isEmpty, !completed, !paused, due < today else { return false }
        guard let reviewed = GoalDeadlineRules.isoDate(lastReviewedOn) else { return true }
        return reviewed <= due
    }

    /// One cadence after `anchor`, plus the days paused before that date (an open pause counts up to
    /// today). A pause that starts once the review is due doesn't move it.
    public static func nextReviewDate(anchor: String, cadence: Cadence?, pauses: [(String, String?)], today: String)
        -> (nextReviewOn: String?, pausedDays: Int) {
        guard let cadence, var next = GoalDeadlineRules.addInterval(anchor, amount: cadence.value, unit: cadence.unit) else {
            return (nil, 0)
        }
        var pausedDays = 0
        for (pausedOn, resumedOn) in pauses.sorted(by: { $0.0 < $1.0 }) {
            let start = pausedOn > anchor ? pausedOn : anchor
            if start >= next { break }
            let days = max(daysBetween(resumedOn ?? today, start), 0)
            next = GoalDeadlineRules.addInterval(next, amount: days, unit: "days")!
            pausedDays += days
        }
        return (next, pausedDays)
    }

    /// describeNextReview (client/src/utils/goalReview.js): when the next review falls under `cadence`, counted
    /// from the last review (else the start date, else creation, else today) with paused days left out. "Next
    /// review Dec 31 · 1 month after the start date (Nov 30)", "Review due today · …", on hold while paused.
    public static func describeNextReview(cadence: Cadence?, lastReviewOn: String?, deferredUntil: String?,
                                          pauses: [(String, String?)], startedAt: String?, createdAt: String?,
                                          paused: Bool, today: String) -> String? {
        guard let cadence, cadence.value != 0, !cadence.unit.isEmpty, !today.isEmpty else { return nil }
        let iso = { (value: String?) -> String? in value.flatMap { $0.count >= 10 ? String($0.prefix(10)) : nil } }
        let last = iso(lastReviewOn)
        let anchor = last ?? iso(startedAt) ?? iso(createdAt) ?? today
        let (next, pausedDays) = nextReviewDate(anchor: anchor, cadence: cadence, pauses: pauses, today: today)
        guard let next else { return nil }
        let plural = { (count: Int, word: String) in "\(count) \(word)\(count == 1 ? "" : "s")" }
        if paused {
            let left = daysBetween(next, today)
            return left > 0
                ? "Next review on hold while the goal is paused · \(plural(left, "day")) left when it resumes"
                : "Next review on hold while the goal is paused · due when it resumes"
        }
        let singular = cadence.unit.hasSuffix("s") ? String(cadence.unit.dropLast()) : cadence.unit
        var reason = "\(plural(cadence.value, singular)) after \(last == nil ? "the start date" : "the last review") "
            + "(\(GoalTiming.formatDueDate(anchor, today: today)))"
        if pausedDays > 0 { reason += ", plus \(plural(pausedDays, "day")) paused" }
        if let deferred = iso(deferredUntil), deferred > next {
            return "Next review \(GoalTiming.formatDueDate(deferred, today: today)) · deferred from \(GoalTiming.formatDueDate(next, today: today))"
        }
        if next == today { return "Review due today · \(reason)" }
        if next < today { return "Review due since \(GoalTiming.formatDueDate(next, today: today)) · \(reason)" }
        return "Next review \(GoalTiming.formatDueDate(next, today: today)) · \(reason)"
    }

    static func daysBetween(_ later: String, _ earlier: String) -> Int {
        guard let end = day(later), let start = day(earlier) else { return 0 }
        return Int((end.timeIntervalSince(start) / 86_400).rounded())
    }

    static func day(_ iso: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: String(iso.prefix(10)))
    }
}
