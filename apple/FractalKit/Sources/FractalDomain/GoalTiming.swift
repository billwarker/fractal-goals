import Foundation

/// How a goal's age and due date read beside its name: client/src/utils/goalTiming.js and goalDueFormat.js.
/// Dates are calendar days in the user's timezone, so callers pass `today` from it.
public enum GoalTiming {
    public enum Tone: String, Sendable { case overdue, soon, normal }

    public struct Due: Sendable, Equatable {
        /// "Today", "5d", "2.4mo", "8.2y", negative once overdue.
        public let label: String
        public let tone: Tone
        public let daysUntil: Int
        /// "Due Oct 22 (in 3 days)", for VoiceOver.
        public let description: String
    }

    static let soonDays = 7
    static let daysPerMonth = 30.44
    static let daysPerYear = 365.0
    static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// "3d", "1.4w", "2.3m", "1.1y" since `createdAt`.
    public static func ageLabel(createdAt: Date?, now: Date = Date()) -> String? {
        guard let createdAt else { return nil }
        let days = Int((now.timeIntervalSince(createdAt) / 86_400).rounded(.down))
        if days < 7 { return "\(days)d" }
        if days < 30 { return String(format: "%.1fw", Double(days) / 7) }
        if days < 365 { return String(format: "%.1fm", Double(days) / 30) }
        return String(format: "%.1fy", Double(days) / 365)
    }

    public static func due(deadline: String?, today: String) -> Due? {
        guard let due = GoalDeadlineRules.isoDate(deadline), let todayIso = GoalDeadlineRules.isoDate(today),
              let dueDay = utcDay(due), let todayDay = utcDay(todayIso) else { return nil }
        let daysUntil = dueDay - todayDay
        let days = abs(daysUntil)
        let months = fixed1(Double(days) / daysPerMonth)
        var span = "\(days)d"
        // Years once months would round to 12, so it never reads "12.0mo".
        if Double(days) >= daysPerYear || Double(months)! >= 12 {
            span = "\(fixed1(Double(days) / daysPerYear))y"
        } else if days >= 30 {
            span = "\(months)mo"
        }
        let label = daysUntil == 0 ? "Today" : "\(daysUntil < 0 ? "-" : "")\(span)"
        let tone: Tone = daysUntil < 0 ? .overdue : (daysUntil <= soonDays ? .soon : .normal)
        let relative = daysUntil == 0 ? "today"
            : daysUntil > 0 ? "in \(daysUntil) \(daysUntil == 1 ? "day" : "days")"
            : "\(-daysUntil) \(daysUntil == -1 ? "day" : "days") overdue"
        return Due(label: label, tone: tone, daysUntil: daysUntil,
                   description: "Due \(absoluteLabel(due, todayIso: "0000")) (\(relative))")
    }

    /// "Oct 22", with the year when it isn't this year's.
    public static func formatDueDate(_ value: String?, today: String?) -> String {
        guard let iso = GoalDeadlineRules.isoDate(value) else { return "" }
        return absoluteLabel(iso, todayIso: GoalDeadlineRules.isoDate(today) ?? iso)
    }

    static func absoluteLabel(_ iso: String, todayIso: String) -> String {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        let label = "\(months[parts[1] - 1]) \(parts[2])"
        return String(parts[0]) == String(todayIso.prefix(4)) ? label : "\(label), \(parts[0])"
    }

    /// Days since 1970-01-01 of a YYYY-MM-DD date, by the Gregorian calendar's arithmetic (Howard Hinnant's
    /// `days_from_civil`): what parsing it at midnight UTC gives, without making a date formatter for every goal.
    static func utcDay(_ iso: String) -> Int? {
        let parts = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        let (month, day) = (parts[1], parts[2])
        let year = parts[0] - (month <= 2 ? 1 : 0)
        let era = (year >= 0 ? year : year - 399) / 400
        let yearOfEra = year - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    /// JavaScript's toFixed(1): halves round away from zero on the decimal shown.
    static func fixed1(_ value: Double) -> String { String(format: "%.1f", value) }

    /// Today's date (YYYY-MM-DD) in a timezone.
    public static func today(in timeZone: TimeZone, now: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }
}
