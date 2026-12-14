import Foundation

/// analytics/pageGridSnap.js: the maths that puts an expanded chart's plot on the page's background
/// grid, its edges on grid lines and, where that costs little space, every tick on one too.
public enum GridSnap {
    // Snapping every point or tick may cost at most this share of the space; past it the chart fills.
    static let maxSnapLoss = 0.1
    static let compactSnapLoss = 0.25

    /// Points to move `position` forward onto the next grid line.
    public static func gridShift(_ position: Double, cell: Double) -> Double {
        let remainder = (position.truncatingRemainder(dividingBy: cell) + cell).truncatingRemainder(dividingBy: cell)
        return remainder < 0.5 || cell - remainder < 0.5 ? 0 : cell - remainder
    }

    /// The length the plot takes within `available`: the longest whose `segments` steps are each a whole
    /// number of `unit`s (so every point or tick lands on a grid line) when that loses little space,
    /// otherwise whole cells, so the chart fills the space with its edges on grid lines.
    public static func snappedLength(_ available: Double, cell: Double, segments: Int = 0, unit: Double? = nil) -> Double {
        let unit = unit ?? cell
        let filled = max(cell, (available / cell).rounded(.down) * cell)
        if segments > 0 {
            let block = unit * Double(segments)
            let snapped = (available / block).rounded(.down) * block
            let maxLoss = available <= cell * 18 ? compactSnapLoss : maxSnapLoss
            if snapped > 0, filled - snapped <= available * maxLoss { return snapped }
        }
        return filled
    }

    /// Chart.js's linear ticks: evenly spaced round values (steps of 1, 2, 2.5 or 5 × 10ⁿ) covering
    /// `lower...upper` in at most `maxCount` steps, first and last tick outside or on the data.
    public static func niceTicks(_ lower: Double, _ upper: Double, maxCount: Int = 5) -> [Double] {
        guard lower.isFinite, upper.isFinite, maxCount > 0 else { return [lower, upper] }
        var low = lower, high = upper
        if high - low < 1e-9 {
            let pad = abs(low) > 0 ? abs(low) * 0.1 : 1
            low -= pad
            high += pad
        }
        let rough = (high - low) / Double(maxCount)
        let magnitude = pow(10, (log10(rough)).rounded(.down))
        let step = [1, 2, 2.5, 5, 10].map { $0 * magnitude }.first { $0 >= rough - 1e-12 } ?? 10 * magnitude
        let first = (low / step).rounded(.down) * step
        let last = (high / step).rounded(.up) * step
        let count = Int(((last - first) / step).rounded())
        return (0...max(count, 1)).map { first + Double($0) * step }
    }
}
