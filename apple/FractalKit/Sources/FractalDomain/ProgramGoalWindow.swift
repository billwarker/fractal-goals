import Foundation

/// client/src/utils/programGoalWindow.js: whether a program is active, which goals it covers, and whether
/// a goal's completion falls in its window. The window rule is checked against
/// tests/fixtures/program_goal_window_cases.json.
public enum ProgramGoalWindow {
    /// getProgramDatePart: the calendar day a date names, "YYYY-MM-DD" (a timestamp in UTC).
    public static func day(_ value: String?) -> String? {
        guard let raw = value?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        if raw.wholeMatch(of: /\d{4}-\d{2}-\d{2}.*/) != nil { return String(raw.prefix(10)) }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = formatter.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
        return date.map(day)
    }

    public static func day(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    public enum Status: String, Sendable { case inactive, upcoming, active, completed }

    /// getProgramStatus.
    public static func status(start: String?, end: String?, on reference: Date) -> Status {
        guard let start = day(start), let end = day(end) else { return .inactive }
        let today = day(reference)
        if today < start { return .upcoming }
        if today > end { return .completed }
        return .active
    }

    /// isGoalInProgramWindow: a goal completed outside the program's dates is out of its window.
    public static func isGoalInWindow(completed: Bool, completedAt: String?, start: String?, end: String?) -> Bool {
        guard completed, let completedDay = day(completedAt), let start = day(start), let end = day(end) else { return true }
        return completedDay >= start && completedDay <= end
    }

    /// expandProgramGoalIds: each goal and everything under it, depth first, each once.
    public static func expand(_ goalIds: [String], children: [String: [String]], include: (String) -> Bool = { _ in true }) -> [String] {
        var visited = Set<String>()
        var ordered: [String] = []
        for goalId in goalIds {
            var stack = [goalId]
            while let current = stack.popLast() {
                guard visited.insert(current).inserted else { continue }
                if include(current) { ordered.append(current) }
                stack.append(contentsOf: (children[current] ?? []).reversed())
            }
        }
        return ordered
    }

    /// dateFallsInProgram: an uncompletion affects the programs whose dates held the completion.
    public static func dayFalls(_ date: String?, start: String?, end: String?) -> Bool {
        guard let date = day(date), let start = day(start), let end = day(end) else { return false }
        return date >= start && date <= end
    }
}
