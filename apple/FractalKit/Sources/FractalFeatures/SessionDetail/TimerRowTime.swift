import Foundation

/// timerRowTime (SessionTimerRow.jsx): a time as the timer row shows it. `day` ("Dec 22") is only set when the time
/// falls on another day than `reference`; a missing time is "--:--".
public struct TimerRowTime: Equatable, Sendable {
    public let day: String?
    public let minutes: String
    public let seconds: String

    public init(_ date: Date?, reference: Date?, timeZone: TimeZone) {
        guard let date else {
            (day, minutes, seconds) = (nil, "--:--", "")
            return
        }
        func text(_ date: Date, _ format: String) -> String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = timeZone
            formatter.dateFormat = format
            return formatter.string(from: date)
        }
        let differs = reference.map { text($0, "yyyy-MM-dd") != text(date, "yyyy-MM-dd") } ?? false
        day = differs ? text(date, "MMM d") : nil
        minutes = text(date, "HH:mm")
        seconds = text(date, ":ss")
    }
}
