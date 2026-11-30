import FractalAPI
import Foundation

/// utils/progressAggregations.js: totals, per-set yields and the best set of an activity's sets, as
/// services/progress_service.py computes them.
public enum ProgressAggregations {
    public struct Result: Equatable, Sendable {
        public var additiveTotals: [String: Double] = [:]
        public var yieldPerSet: [(index: Int, yield: Double)] = []
        public var totalYield: Double?
        public var bestSetIndex: Int?
        public var bestSetYield: Double?
        public var bestSetValues: [String: Double] = [:]

        public static func == (lhs: Result, rhs: Result) -> Bool {
            lhs.additiveTotals == rhs.additiveTotals && lhs.totalYield == rhs.totalYield
                && lhs.bestSetIndex == rhs.bestSetIndex && lhs.bestSetYield == rhs.bestSetYield
                && lhs.bestSetValues == rhs.bestSetValues
                && lhs.yieldPerSet.map(\.index) == rhs.yieldPerSet.map(\.index)
                && lhs.yieldPerSet.map(\.yield) == rhs.yieldPerSet.map(\.yield)
        }

        /// The server's `derived_summary.auto_aggregations`.
        public init(server value: JSONValue) {
            additiveTotals = (value["additive_totals"]?.object ?? [:]).compactMapValues(\.number)
            yieldPerSet = (value["yield_per_set"]?.array ?? []).compactMap { entry in
                guard let index = entry["set_index"]?.number, let yield = entry["yield"]?.number else { return nil }
                return (Int(index), yield)
            }
            totalYield = value["total_yield"]?.number
            bestSetIndex = value["best_set_index"]?.number.map { Int($0) }
            bestSetYield = value["best_set_yield"]?.number
            bestSetValues = (value["best_set_values"]?.object ?? [:]).compactMapValues(\.number)
        }

        public init() {}
    }

    static func numeric(_ value: JSONValue?) -> Double? {
        switch value {
        case .number(let number): number
        case .string(let text): text.trimmingCharacters(in: .whitespaces).isEmpty ? nil : Double(text)
        case .bool(let flag): flag ? 1 : 0
        default: nil
        }
    }

    static func metricId(_ metric: JSONValue) -> String? {
        metric["metric_id"]?.string ?? metric["metric_definition_id"]?.string
    }

    public static func tracked(_ definitions: [JSONValue]) -> [JSONValue] {
        definitions.filter { $0["track_progress"]?.bool != false }
    }

    public static func canComputeYield(_ definitions: [JSONValue]) -> Bool {
        definitions.count >= 2 && definitions.allSatisfy { $0["is_multiplicative"]?.bool == true }
    }

    public static func compute(sets: [JSONValue], definitions: [JSONValue]) -> Result {
        var result = Result()
        guard !definitions.isEmpty, !sets.isEmpty else { return result }
        let hasYield = canComputeYield(definitions)
        let values = sets.map { set in
            Dictionary((set["metrics"]?.array ?? []).compactMap { metric in metricId(metric).map { ($0, numeric(metric["value"])) } },
                       uniquingKeysWith: { _, last in last })
        }

        for definition in definitions where definition["is_additive"]?.bool != false {
            guard let id = definition["id"]?.string else { continue }
            let found = sets.flatMap { set in
                (set["metrics"]?.array ?? []).filter { metricId($0) == id }.compactMap { numeric($0["value"]) }
            }
            if !found.isEmpty { result.additiveTotals[id] = found.reduce(0, +) }
        }

        let yieldOf = { (index: Int) -> Double? in
            var product = 1.0
            for definition in definitions {
                guard let id = definition["id"]?.string, let value = values[index][id] ?? nil else { return nil }
                product *= value
            }
            return product
        }
        if hasYield {
            for index in sets.indices {
                if let yield = yieldOf(index) { result.yieldPerSet.append((index, yield)) }
            }
            if !result.yieldPerSet.isEmpty { result.totalYield = result.yieldPerSet.map(\.yield).reduce(0, +) }
        }

        if let anchor = definitions.first(where: { $0["is_best_set_metric"]?.bool == true }) {
            result.bestSetIndex = bestSetIndex(values, definitions, primary: anchor)
        } else if hasYield, var best = result.yieldPerSet.first {
            for entry in result.yieldPerSet.dropFirst() where entry.yield > best.yield { best = entry }
            result.bestSetIndex = best.index
            result.bestSetYield = best.yield
        } else if let primary = definitions.first {
            result.bestSetIndex = bestSetIndex(values, definitions, primary: primary)
        }

        if let best = result.bestSetIndex, best < sets.count {
            for metric in sets[best]["metrics"]?.array ?? [] {
                if let id = metricId(metric), let value = numeric(metric["value"]) { result.bestSetValues[id] = value }
            }
            if hasYield, result.bestSetYield == nil { result.bestSetYield = yieldOf(best) }
        }
        return result
    }

    static func bestSetIndex(_ values: [[String: Double?]], _ definitions: [JSONValue], primary: JSONValue) -> Int? {
        let ranked = [primary] + definitions.filter { $0["id"]?.string != primary["id"]?.string }
        var bestIndex: Int?
        var bestValues: [Double?]?
        for (index, set) in values.enumerated() {
            let candidate = ranked.map { definition in definition["id"]?.string.flatMap { set[$0] ?? nil } }
            guard candidate[0] != nil else { continue }
            var better = bestValues == nil
            if let incumbent = bestValues {
                for (rank, definition) in ranked.enumerated() {
                    let (mine, theirs) = (candidate[rank], incumbent[rank])
                    if mine == theirs { continue }
                    guard let mine else { break }
                    guard let theirs else { better = true; break }
                    better = definition["higher_is_better"]?.bool != false ? mine > theirs : mine < theirs
                    break
                }
            }
            if better {
                bestIndex = index
                bestValues = candidate
            }
        }
        return bestIndex
    }

    /// formatAggValue: whole numbers bare, else one decimal without a trailing ".0".
    public static func format(_ value: Double) -> String {
        if value.rounded() == value, abs(value) < 1e15 { return String(Int(value)) }
        let text = String(format: "%.1f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    /// A metric's value as JavaScript prints it: `${m.value}`.
    public static func display(_ value: JSONValue?) -> String {
        switch value {
        case .number(let number): number.rounded() == number && abs(number) < 1e15 ? String(Int(number)) : String(number)
        case .string(let text): text
        case .bool(let flag): flag ? "true" : "false"
        default: ""
        }
    }

    /// JavaScript truthiness for a metric value: 0, "" and null hide a metric.
    public static func truthy(_ value: JSONValue?) -> Bool {
        switch value {
        case .number(let number): number != 0 && !number.isNaN
        case .string(let text): !text.isEmpty
        case .bool(let flag): flag
        case .array, .object: true
        default: false
        }
    }
}

/// components/common/ProgressHint.jsx: the change from the last time, "(▲4.2%)" or "(+3)".
public enum ProgressHint {
    public enum Tone: Sendable { case improved, regressed, neutral }

    public static func text(metricId: String, setIndex: Int? = nil, comparison: JSONValue?,
                            mode: String, completed: Bool = false) -> (label: String, tone: Tone)? {
        guard let comparison, comparison["is_first_instance"]?.bool != true,
              let metric = comparison["metric_comparisons"]?.array?.first(where: {
                  $0["metric_id"]?.string == metricId || $0["metric_definition_id"]?.string == metricId
              })
        else { return nil }
        var item = metric
        if let setIndex, let sets = metric["set_comparisons"]?.array, !sets.isEmpty {
            guard let found = sets.first(where: { $0["set_index"]?.number.map(Int.init) == setIndex }),
                  !(found["previous_value"]?.isNull ?? true) else { return nil }
            item = found
        }
        let hasCurrent = item["current_value"] != nil && item["current_value"]?.isNull != true
        let deltaLabel = format(item, mode: mode)
        let showsDelta = completed || hasCurrent || (item["current_value"] == nil && deltaLabel != nil)
        if !showsDelta {
            guard let previous = item["previous_value"]?.number else { return nil }
            return ("(last \(ProgressAggregations.format(previous)))", .neutral)
        }
        guard let label = deltaLabel else { return nil }
        let improved = item["improved"]?.bool ?? item["is_improvement"]?.bool ?? false
        let regressed = item["regressed"]?.bool ?? item["is_regression"]?.bool ?? false
        let tone: Tone = improved ? .improved : regressed ? .regressed : .neutral
        return ("(\(label))", tone)
    }

    static func magnitude(_ value: Double) -> String {
        let size = abs(value)
        if size.rounded() == size { return String(Int(size)) }
        let text = String(format: "%.1f", size)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    static func signed(_ delta: Double) -> String {
        delta > 0 ? "+\(magnitude(delta))" : delta < 0 ? "-\(magnitude(delta))" : "0"
    }

    static func format(_ item: JSONValue, mode: String) -> String? {
        let delta = item["delta"]?.number ?? item["value_delta"]?.number
        let percent = item["pct_change"]?.number ?? item["percent_delta"]?.number
        let improved = item["improved"]?.bool ?? item["is_improvement"]?.bool ?? false
        let regressed = item["regressed"]?.bool ?? item["is_regression"]?.bool ?? false
        if mode == "absolute" { return delta.map(signed) }
        if let percent {
            return improved ? "▲\(magnitude(percent))%"
                : regressed ? "▼\(magnitude(percent))%" : "0%"
        }
        return delta.map(signed)
    }

    /// ActivityCard's TotalDelta, after a total yield: " (▲4.2%)", or nil when unchanged.
    public static func total(current: Double, previous: Double, mode: String) -> (label: String, improved: Bool)? {
        let delta = current - previous
        guard delta != 0 else { return nil }
        let improved = delta > 0
        let label: String
        if mode == "absolute" || previous == 0 {
            label = "\(delta > 0 ? "+" : "")\(ProgressAggregations.format(delta))"
        } else {
            label = "\(improved ? "▲" : "▼")\(ProgressAggregations.format(abs(delta / previous * 100)))%"
        }
        return ("(\(label))", improved)
    }
}
