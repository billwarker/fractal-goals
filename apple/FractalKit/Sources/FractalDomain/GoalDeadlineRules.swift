import Foundation

/// Soft guidance for goal due dates: a date that breaks a rule is still saved, and these warnings say why
/// it may be off. Mirrors services/goal_deadline_rules.py and client/src/utils/goalDeadlineRules.js, all
/// checked against tests/fixtures/goal_deadline_cases.json. Dates are ISO days (YYYY-MM-DD).
public enum GoalDeadlineRules {
    public struct Context: Sendable {
        public var parentDeadline: String?
        public var childDeadlines: [String?]
        public var startedAt: String?
        public var horizonMin: (amount: Int?, unit: String?)?
        public var horizonMax: (amount: Int?, unit: String?)?
        public var programStart: String?
        public var programEnd: String?

        public init(parentDeadline: String? = nil, childDeadlines: [String?] = [], startedAt: String? = nil,
                    horizonMin: (amount: Int?, unit: String?)? = nil, horizonMax: (amount: Int?, unit: String?)? = nil,
                    programStart: String? = nil, programEnd: String? = nil) {
            self.parentDeadline = parentDeadline
            self.childDeadlines = childDeadlines
            self.startedAt = startedAt
            self.horizonMin = horizonMin
            self.horizonMax = horizonMax
            self.programStart = programStart
            self.programEnd = programEnd
        }
    }

    public enum Warning: Sendable, Equatable {
        case outsideProgram(start: String, end: String)
        case beforeHorizon(earliest: String)
        case afterHorizon(latest: String)
        case afterParent(parentDeadline: String)
        case childrenAfter(count: Int, latest: String)

        public func describe(formatDate: (String) -> String = { $0 }) -> String {
            switch self {
            case .outsideProgram(let start, let end): "Outside the program (\(formatDate(start)) – \(formatDate(end)))"
            case .beforeHorizon(let earliest): "Sooner than this level usually allows (from \(formatDate(earliest)))"
            case .afterHorizon(let latest): "Later than this level usually allows (by \(formatDate(latest)))"
            case .afterParent(let parent): "After the parent goal’s due date (\(formatDate(parent)))"
            case .childrenAfter(let count, let latest):
                "\(count) child \(count == 1 ? "goal is" : "goals are") due later (latest \(formatDate(latest)))"
            }
        }
    }

    /// The first ten characters of a date or date-time, when they are an ISO day.
    public static func isoDate(_ value: String?) -> String? {
        guard let value, value.count >= 10 else { return nil }
        let day = String(value.prefix(10))
        let pattern = /^\d{4}-\d{2}-\d{2}$/
        return day.wholeMatch(of: pattern) == nil ? nil : day
    }

    /// `anchor` moved by a level interval; units under a day stay on the anchor's date.
    public static func addInterval(_ anchor: String, amount: Int?, unit: String?) -> String? {
        guard let amount, let unit else { return nil }
        let parts = anchor.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let (year, month, day) = (parts[0], parts[1], parts[2])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        switch unit {
        case "days", "weeks":
            let start = calendar.date(from: DateComponents(year: year, month: month, day: day))!
            let moved = calendar.date(byAdding: .day, value: amount * (unit == "weeks" ? 7 : 1), to: start)!
            let result = calendar.dateComponents([.year, .month, .day], from: moved)
            return format(result.year!, result.month!, result.day!)
        case "months", "years", "decades":
            let monthIndex = month - 1 + amount * ["months": 1, "years": 12, "decades": 120][unit]!
            let nextYear = year + Int((Double(monthIndex) / 12).rounded(.down))
            let nextMonth = ((monthIndex % 12) + 12) % 12 + 1
            let first = calendar.date(from: DateComponents(year: nextYear, month: nextMonth, day: 1))!
            let lastDay = calendar.range(of: .day, in: .month, for: first)!.count
            return format(nextYear, nextMonth, min(day, lastDay))
        case "minutes", "hours":
            return anchor
        default:
            return nil
        }
    }

    /// Warnings for a proposed due date, in the server's order; empty when it fits every rule.
    public static func warnings(for deadlineValue: String?, context: Context) -> [Warning] {
        guard let deadline = isoDate(deadlineValue) else { return [] }
        var warnings: [Warning] = []
        if let start = isoDate(context.programStart), let end = isoDate(context.programEnd),
           !(start <= deadline && deadline <= end) {
            warnings.append(.outsideProgram(start: start, end: end))
        }
        if let startedAt = isoDate(context.startedAt) {
            if let earliest = addInterval(startedAt, amount: context.horizonMin?.amount, unit: context.horizonMin?.unit),
               deadline < earliest {
                warnings.append(.beforeHorizon(earliest: earliest))
            }
            if let latest = addInterval(startedAt, amount: context.horizonMax?.amount, unit: context.horizonMax?.unit),
               deadline > latest {
                warnings.append(.afterHorizon(latest: latest))
            }
        }
        if let parent = isoDate(context.parentDeadline), deadline > parent {
            warnings.append(.afterParent(parentDeadline: parent))
        }
        let later = context.childDeadlines.compactMap(isoDate).filter { $0 > deadline }.sorted()
        if let latest = later.last {
            warnings.append(.childrenAfter(count: later.count, latest: latest))
        }
        return warnings
    }

    private static func format(_ year: Int, _ month: Int, _ day: Int) -> String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }
}
