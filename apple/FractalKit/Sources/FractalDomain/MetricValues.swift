import FractalAPI
import Foundation

/// client/src/utils/sessionActivityMetrics.js: how a metric's value reads in its field and how what was
/// typed is stored, by the metric definition's input type, precision and bounds.
public enum MetricValues {
    /// formatDuration: "05:07"; "--:--" for none.
    public static func clock(_ seconds: Double?) -> String {
        guard let seconds else { return "--:--" }
        let whole = Int(seconds)
        return String(format: "%02d:%02d", whole / 60, whole % 60)
    }

    public static func isEmpty(_ value: JSONValue?) -> Bool {
        guard let value, !value.isNull else { return true }
        return value.string == ""
    }

    public static func precision(_ definition: JSONValue?) -> Int {
        let type = definition?["input_type"]?.string
        if type == "integer" { return 0 }
        let fallback = type == "duration" ? 0 : 2
        guard let precision = definition?["precision"]?.number else { return fallback }
        return precision.rounded() == precision ? min(6, max(0, Int(precision))) : fallback
    }

    static func round(_ value: Double, _ precision: Int) -> Double {
        let factor = pow(10, Double(precision))
        return ((value + .ulpOfOne) * factor).rounded() / factor
    }

    static func number(_ value: JSONValue?) -> Double? {
        value?.number ?? value?.string.flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }
    }

    /// formatDurationMetricValue: seconds as "MM:SS" (with decimals at a precision).
    public static func durationText(_ value: JSONValue?, precision: Int) -> String {
        guard let value, !value.isNull else { return "" }
        if let text = value.string, text.contains(":") { return text }
        guard let seconds = number(value) else { return value.string ?? "" }
        let total = max(0, round(seconds, precision))
        let minutes = Int((total / 60).rounded(.down))
        let rest = round(total - Double(minutes * 60), precision)
        let restText = precision > 0
            ? String(format: "%0\(precision + 3).\(precision)f", rest)
            : String(format: "%02d", Int(rest))
        return String(format: "%02d", minutes) + ":" + restText
    }

    /// parseDurationMetricInput: "90", "1:30", "1:30.5" as seconds; nil when it isn't one.
    static func parseDuration(_ text: String, precision: Int) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let seconds = Double(trimmed), trimmed.allSatisfy({ $0.isNumber || $0 == "." }) { return max(0, round(seconds, precision)) }
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let minutes = Int(parts[0]), let seconds = Double(parts[1]), seconds < 60,
              parts[1].count >= 1, parts[1].split(separator: ".").first.map({ $0.count <= 2 }) == true else { return nil }
        return round(Double(minutes) * 60 + seconds, precision)
    }

    /// formatMetricValueForInput: what the field shows for a stored value.
    public static func inputText(_ definition: JSONValue?, _ value: JSONValue?) -> String {
        guard let value, !value.isNull, value.string != "" else { return "" }
        switch definition?["input_type"]?.string {
        case "duration": return durationText(value, precision: precision(definition))
        case "integer": if let n = number(value) { return String(Int(n)) }
        case "number": if let n = number(value) { return String(format: "%.\(precision(definition))f", n) }
        default: break
        }
        if let n = value.number { return n.rounded() == n ? String(Int(n)) : String(n) }
        return value.string ?? ""
    }

    static func clamp(_ definition: JSONValue?, _ value: Double) -> Double {
        var next = value
        if let low = number(definition?["min_value"]) { next = max(low, next) }
        if let high = number(definition?["max_value"]) { next = min(high, next) }
        return next
    }

    /// MathKeyBar's "= result": what an expression typed in a field works out to ("12+4" → 16), nil unless the text
    /// is an expression (an operator past a leading sign) that works out.
    public static func expressionResult(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let body = trimmed.hasPrefix("+") || trimmed.hasPrefix("-") ? String(trimmed.dropFirst()) : trimmed
        guard body.rangeOfCharacter(from: CharacterSet(charactersIn: "+-*/×÷−()")) != nil else { return nil }
        return Arithmetic.evaluate(trimmed)
    }

    /// MathKeyBar's formatResult: no float noise ("0.30000000000000004" → "0.3"), no trailing zeros.
    public static func formatResult(_ value: Double) -> String {
        let rounded = (value * 1_000_000).rounded() / 1_000_000
        return rounded.rounded() == rounded && abs(rounded) < 1e15 ? String(Int(rounded)) : String(rounded)
    }

    /// normalizeMetricValueForStorage: what to store for what was typed; "" for nothing, nil when it
    /// can't be read (the field keeps its draft).
    public static func storage(_ definition: JSONValue?, _ typed: String) -> String? {
        let trimmed = typed.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "" }
        let precision = precision(definition)
        let integer = definition?["input_type"]?.string == "integer"
        var value: Double
        if definition?["input_type"]?.string == "duration" {
            guard let seconds = parseDuration(trimmed, precision: precision) else { return trimmed }
            value = seconds
        } else if let literal = Double(trimmed), trimmed.range(of: #"^[+-]?(\d+(\.\d*)?|\.\d+)$"#, options: .regularExpression) != nil {
            value = integer ? literal.rounded(.towardZero) : literal
        } else {
            guard let result = Arithmetic.evaluate(trimmed) else { return nil }
            value = integer ? result.rounded(.towardZero) : result
        }
        let stored = round(clamp(definition, value), precision)
        return stored.rounded() == stored && abs(stored) < 1e15 ? String(Int(stored)) : String(stored)
    }

    /// getMetricDefaultStorageValue.
    public static func defaultValue(_ definition: JSONValue) -> JSONValue {
        guard let raw = definition["default_value"], !raw.isNull, raw.string != "" else { return "" }
        let text = raw.string ?? raw.number.map { $0.rounded() == $0 ? String(Int($0)) : String($0) } ?? ""
        return storage(definition, text).map(JSONValue.string) ?? ""
    }

    /// buildEmptySet: a blank set with each metric's default (one per metric and split, with splits).
    public static func emptySet(_ definition: JSONValue?, id: String) -> JSONValue {
        let metrics = definition?["metric_definitions"]?.array ?? []
        let splits = hasSplits(definition) ? definition?["split_definitions"]?.array ?? [] : []
        let rows: [JSONValue] = splits.isEmpty
            ? metrics.map { ["metric_id": $0["id"] ?? .null, "value": defaultValue($0)] }
            : splits.flatMap { split in metrics.map { ["metric_id": $0["id"] ?? .null, "split_id": split["id"] ?? .null, "value": defaultValue($0)] } }
        return ["instance_id": .string(id), "completed": false, "metrics": .array(rows)]
    }

    public static func hasSplits(_ definition: JSONValue?) -> Bool {
        definition?["has_splits"]?.bool == true && !(definition?["split_definitions"]?.array ?? []).isEmpty
    }

    static func metricId(_ metric: JSONValue) -> String? { (metric["metric_id"] ?? metric["metric_definition_id"])?.string }
    static func splitId(_ metric: JSONValue) -> String? {
        (metric["split_id"].nonNull ?? metric["split_definition_id"])?.string
    }

    /// The value of a metric (in a split) among a set's or an instance's metrics.
    public static func value(_ metrics: [JSONValue], metricId id: String, splitId split: String?) -> JSONValue? {
        metrics.first { metricId($0) == id && splitId($0) == split }?["value"]
    }

    /// The metrics with one value set (added when missing).
    public static func setting(_ metrics: [JSONValue], metricId id: String, splitId split: String?, to value: JSONValue) -> [JSONValue] {
        var rows = metrics
        if let index = rows.firstIndex(where: { metricId($0) == id && splitId($0) == split }) {
            var row = rows[index].object ?? [:]
            row["value"] = value
            rows[index] = .object(row)
        } else {
            var row: [String: JSONValue] = ["metric_id": .string(id), "value": value]
            if let split { row["split_id"] = .string(split) }
            rows.append(.object(row))
        }
        return rows
    }

    /// parseDurationExpression: a countdown's length ("30m", "1h30m", "2:30"); nil unless positive.
    public static func targetDuration(_ text: String) -> Double? {
        guard let parsed = TimeExpression.parse(text), parsed.base == nil, !parsed.signed, parsed.seconds > 0 else { return nil }
        return parsed.seconds
    }
}

/// evaluateArithmeticExpression: + − × ÷ * / and parentheses, nothing else.
enum Arithmetic {
    static func evaluate(_ text: String) -> Double? {
        var parser = Parser(characters: Array(text.replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-")))
        guard let result = parser.expression(), parser.atEnd, result.isFinite else { return nil }
        return result
    }

    struct Parser {
        var characters: [Character]
        var index = 0

        var atEnd: Bool { mutating get { skip(); return index == characters.count } }

        mutating func skip() { while index < characters.count, characters[index] == " " { index += 1 } }

        mutating func peek() -> Character? { skip(); return index < characters.count ? characters[index] : nil }

        mutating func expression() -> Double? {
            guard var value = term() else { return nil }
            while let op = peek(), op == "+" || op == "-" {
                index += 1
                guard let next = term() else { return nil }
                value = op == "+" ? value + next : value - next
            }
            return value
        }

        mutating func term() -> Double? {
            guard var value = factor() else { return nil }
            while let op = peek(), op == "*" || op == "/" {
                index += 1
                guard let next = factor() else { return nil }
                if op == "/" && next == 0 { return nil }
                value = op == "*" ? value * next : value / next
            }
            return value
        }

        mutating func factor() -> Double? {
            guard let next = peek() else { return nil }
            if next == "-" || next == "+" {
                index += 1
                return factor().map { next == "-" ? -$0 : $0 }
            }
            if next == "(" {
                index += 1
                guard let value = expression(), peek() == ")" else { return nil }
                index += 1
                return value
            }
            var digits = ""
            while index < characters.count, characters[index].isNumber || characters[index] == "." {
                digits.append(characters[index])
                index += 1
            }
            return Double(digits)
        }
    }
}

/// client/src/utils/timeExpressions.js: one grammar for a countdown's length ("30m", "1h30m", "2:30")
/// and a start/stop adjustment ("+10m", "-1h30m", "now", "now - 30m").
public enum TimeExpression {
    public static let adjustmentHint = "Use +10m, -1h30m, now, or now - 30m"
    public static let durationHint = "Use 30m, 1h30m, or 2:30"

    static func tokens(_ text: String) -> [String]? {
        let pattern = try! NSRegularExpression(pattern: #"\G\s*(now|[+-]|\d+(?:\.\d+)?\s*[hms]|\d+:\d{1,2}(?::\d{1,2})?)\s*"#)
        let input = text.lowercased() as NSString
        var tokens: [String] = []
        var location = 0
        while location < input.length {
            guard let match = pattern.firstMatch(in: input as String, range: NSRange(location: location, length: input.length - location)),
                  match.range.location == location, match.range.length > 0 else { return nil }
            tokens.append(input.substring(with: match.range(at: 1)).replacingOccurrences(of: " ", with: ""))
            location += match.range.length
        }
        return tokens
    }

    /// `base` is "now" or nil, `seconds` the whole offset, `signed` whether it began with + or -.
    public static func parse(_ text: String) -> (base: String?, seconds: Double, signed: Bool)? {
        guard let tokens = tokens(text), !tokens.isEmpty else { return nil }
        let isSign = { (token: String?) in token == "+" || token == "-" }
        let isClock = { (token: String?) in token?.contains(":") == true }
        let isUnit = { (token: String?) in (token?.first?.isNumber ?? false) && !isClock(token) }
        var index = 0
        let base: String? = tokens[0] == "now" ? "now" : nil
        if base != nil { index += 1 }
        let signed = base == nil && isSign(tokens[0])
        var seconds = 0.0, groups = 0
        let at = { (i: Int) in i < tokens.count ? tokens[i] : nil }
        while index < tokens.count {
            var sign = 1.0
            if isSign(at(index)) {
                sign = at(index) == "-" ? -1 : 1
                index += 1
            } else if base != nil || groups > 0 {
                return nil
            }
            var group: Double?
            if isClock(at(index)) {
                let parts = at(index)!.split(separator: ":").compactMap { Double($0) }
                if parts.dropFirst().contains(where: { $0 >= 60 }) { return nil }
                group = parts.reduce(0) { $0 * 60 + $1 }
                index += 1
            } else {
                var lastUnit = Double.infinity
                while isUnit(at(index)) {
                    let token = at(index)!
                    let unit: Double = ["h": 3600, "m": 60, "s": 1][token.last!] ?? 1
                    if unit >= lastUnit { return nil }
                    lastUnit = unit
                    group = (group ?? 0) + (Double(token.dropLast()) ?? 0) * unit
                    index += 1
                }
            }
            guard let group, group.isFinite else { return nil }
            seconds += sign * group
            groups += 1
        }
        return (base, seconds.rounded(), signed)
    }

    /// resolveTimeExpression: the time an adjustment names, from now or from the field's time.
    public static func resolve(_ text: String, base: Date?, now: Date = Date()) throws -> Date {
        struct Failure: Error, LocalizedError { let errorDescription: String? }
        guard let parsed = parse(text), parsed.base != nil || parsed.signed else { throw Failure(errorDescription: adjustmentHint) }
        let from = parsed.base == "now" ? now : base
        guard let from else { throw Failure(errorDescription: "No time set yet. Use now or now - 30m") }
        return from.addingTimeInterval(parsed.seconds)
    }
}
