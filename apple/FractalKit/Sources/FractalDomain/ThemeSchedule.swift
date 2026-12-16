import Foundation

/// Which theme a preference shows at a local time. Mirrors client/src/utils/themeSchedule.js over
/// tests/fixtures/theme_schedule_cases.json. Pure: the caller supplies the clock and the system scheme.
public struct ThemePreference: Sendable, Equatable, Codable {
    public enum Mode: String, Sendable, Codable, CaseIterable { case system, light, dark, schedule }

    public var mode: Mode
    public var darkFrom: String
    public var lightFrom: String

    public static let standard = ThemePreference(mode: .system, darkFrom: "20:00", lightFrom: "07:00")

    public init(mode: Mode, darkFrom: String, lightFrom: String) {
        self.mode = mode
        self.darkFrom = darkFrom
        self.lightFrom = lightFrom
    }

    /// Any stored or server value, made complete and valid.
    public init(mode: String?, darkFrom: String?, lightFrom: String?) {
        self.mode = mode.flatMap(Mode.init(rawValue:)) ?? Self.standard.mode
        self.darkFrom = darkFrom.flatMap(Self.minutes) != nil ? darkFrom! : Self.standard.darkFrom
        self.lightFrom = lightFrom.flatMap(Self.minutes) != nil ? lightFrom! : Self.standard.lightFrom
    }

    public enum Theme: String, Sendable { case light, dark }

    /// The theme at `minute` minutes past local midnight.
    public func theme(atMinute minute: Int, systemPrefersLight: Bool) -> Theme {
        switch mode {
        case .light: return .light
        case .dark: return .dark
        case .system: return systemPrefersLight ? .light : .dark
        case .schedule: return isScheduledDark(minute) ? .dark : .light
        }
    }

    /// Minutes from `minute` until the schedule next changes theme, strictly later; nil when it never does.
    public func minutesUntilNextSwitch(fromMinute minute: Int) -> Int? {
        guard mode == .schedule, let dark = Self.minutes(darkFrom), let light = Self.minutes(lightFrom), dark != light else {
            return nil
        }
        return [dark, light].map { at in at > minute ? at - minute : at + 24 * 60 - minute }.min()
    }

    /// Dark runs from `darkFrom` up to, not including, `lightFrom`, wrapping past midnight. Equal times stay dark.
    private func isScheduledDark(_ minute: Int) -> Bool {
        let dark = Self.minutes(darkFrom)!, light = Self.minutes(lightFrom)!
        if dark == light { return true }
        if dark < light { return minute >= dark && minute < light }
        return minute >= dark || minute < light
    }

    /// Minutes past midnight for "HH:MM" (00:00–23:59), else nil.
    public static func minutes(_ value: String) -> Int? {
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let hours = Int(parts[0]), let minutes = Int(parts[1]), hours < 24, minutes < 60 else { return nil }
        return hours * 60 + minutes
    }
}
