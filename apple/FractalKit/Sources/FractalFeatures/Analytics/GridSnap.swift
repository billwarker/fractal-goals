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

    /// Round ticks for `lower...upper` that fill `cells` grid cells with every tick on a grid line: of the
    /// round steps (1, 2, 2.5 or 5 × 10ⁿ), the one whose steps, each a whole number of cells (at least
    /// `minCellsPerStep`, so labels don't crowd, and at least `minSteps` of them), leave the fewest cells unused. The ticks may run one step
    /// past the data when that fills more. Ties go to no extra step, then to a step nearer
    /// `preferredSteps` ticks. Returns the ticks and the cells each step spans.
    public static func fittedTicks(_ lower: Double, _ upper: Double, cells: Int, minCellsPerStep: Int = 2,
                                   minSteps: Int = 3, preferredSteps: Int = 5) -> (ticks: [Double], cellsPerStep: Int)? {
        guard lower.isFinite, upper.isFinite, cells >= minCellsPerStep else { return nil }
        var low = lower, high = upper
        if high - low < 1e-9 {
            let pad = abs(low) > 0 ? abs(low) * 0.1 : 1
            low -= pad
            high += pad
        }
        let exponent = Int(log10(high - low).rounded(.down))
        var best: (ticks: [Double], cellsPerStep: Int, score: (Int, Int, Int))?
        for power in (exponent - 2)...(exponent + 1) {
            for multiplier in [1, 2, 2.5, 5] {
                let step = multiplier * pow(10, Double(power))
                let first = (low / step + 1e-9).rounded(.down) * step
                let last = (high / step - 1e-9).rounded(.up) * step
                let covering = max(1, Int(((last - first) / step).rounded()))
                for extra in 0...1 {
                    let steps = covering + extra
                    let perStep = cells / steps
                    guard steps >= minSteps, perStep >= minCellsPerStep else { continue }
                    // Fewest unused cells, then no extra step, then nearest the preferred count.
                    let score = (perStep * steps, -extra, -abs(steps - preferredSteps))
                    if best == nil || score > best!.score {
                        let ticks = (0...steps).map { first + Double($0) * step }
                        best = (ticks, perStep, score)
                    }
                }
            }
        }
        return best.map { ($0.ticks, $0.cellsPerStep) }
    }
}
