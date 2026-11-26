/// client/src/utils/sessionTime.js and sessionRuntime.js.
public enum SessionTime {
    /// "05:07", "1:02:03"; "--:--" for none.
    public static func clock(_ totalSeconds: Double?, empty: String = "--:--") -> String {
        guard let totalSeconds, totalSeconds > 0, !totalSeconds.isNaN else { return empty }
        let seconds = Int(totalSeconds.rounded(.down))
        let hours = seconds / 3600, minutes = (seconds % 3600) / 60, rest = seconds % 60
        let tail = String(format: "%02d:%02d", minutes, rest)
        return hours > 0 ? "\(hours):\(tail)" : tail
    }

    public static let defaultTemplateColor = "#4A90E2"
    public static let quickSessionName = "Quick Session"
}
