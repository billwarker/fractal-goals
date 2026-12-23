import Foundation
import Testing
@testable import FractalFeatures

@Suite("The timer row's times")
struct TimerRowTimeTests {
    private let utc = TimeZone(identifier: "UTC")!
    private let evening = Date(timeIntervalSince1970: 1_797_880_326) // 2026-12-21 19:12:06 UTC

    @Test func namesTheDayOnlyWhenItDiffers() {
        let same = TimerRowTime(evening, reference: evening.addingTimeInterval(-3600), timeZone: utc)
        #expect(same.day == nil)
        #expect(same.minutes == "19:12")
        #expect(same.seconds == ":06")
        let next = TimerRowTime(evening.addingTimeInterval(5 * 3600), reference: evening, timeZone: utc)
        #expect(next.day == "Dec 22")
        #expect(next.minutes == "00:12")
    }

    @Test func theDayFollowsTheUsersTimeZone() {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        #expect(TimerRowTime(evening, reference: evening.addingTimeInterval(-6 * 3600), timeZone: tokyo).day == "Dec 22")
    }

    @Test func aMissingTimeIsAGap() {
        #expect(TimerRowTime(nil, reference: evening, timeZone: utc).minutes == "--:--")
    }
}
