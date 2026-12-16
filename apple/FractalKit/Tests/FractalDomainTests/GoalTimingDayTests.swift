import Foundation
import Testing
@testable import FractalDomain

@Suite("A due date's day count is the calendar's")
struct GoalTimingDayTests {
    /// GoalTiming counts days by arithmetic; it must agree with parsing the date at midnight UTC, leap days and all.
    @Test func dayCountsMatchParsingAtMidnightUTC() {
        let samples = ["1970-01-01", "1999-12-31", "2000-02-29", "2000-03-01", "2024-02-29", "2026-12-16", "2100-03-01",
                       "2027-01-01", "1969-12-31", "2400-02-29"]
        for iso in samples {
            let parsed = GoalReview.day(iso).map { Int(($0.timeIntervalSince1970 / 86_400).rounded()) }
            #expect(GoalTiming.utcDay(iso) == parsed, "\(iso)")
        }
        #expect(GoalTiming.utcDay("2026-13-01") == nil)
        #expect(GoalTiming.utcDay("not a date") == nil)
    }
}
