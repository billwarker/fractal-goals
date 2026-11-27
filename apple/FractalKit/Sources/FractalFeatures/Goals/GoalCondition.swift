import FractalAPI
import Foundation

/// A goal's activity threshold (utils/goalConditions.js and goalConditionText.js): the editor's draft,
/// its validation (the server's rules and words, checked against
/// tests/fixtures/goal_condition_validation_cases.json), the payload it saves, and its sentence.
public enum GoalCondition {
    public static let completionLabels = ["activity_threshold": "Activity threshold", "children": "All child goals",
                                          "manual": "Manually"]
    public static let kinds: [(value: String, label: String, measures: [String])] = [
        ("single_session", "Single session", ["sets", "yield", "set_yield"]),
        ("cumulative", "Cumulative", ["metric", "yield"]),
        ("consistency", "Consistency", ["sets"]),
    ]
    public static let ruleOperators = [">=", ">", "<=", "<", "=="]
    public static let totalOperators = [">=", ">", "<=", "<"]
    public static let symbols = [">=": "≥", ">": ">", "<=": "≤", "<": "<", "==": "="]
    static let maxRules = 10, maxTags = 10, maxMinSets = 100, maxRequiredCount = 10_000
    static let maxValue = 9_999_999_999.9999
    public static let maxNameLength = 120

    public struct Rule: Equatable, Sendable {
        public var metricId: String
        public var op: String
        public var value: String

        public init(metricId: String, op: String, value: String) {
            self.metricId = metricId
            self.op = op
            self.value = value
        }
    }

    /// The editor's draft: numbers as typed, so a field can be empty mid-edit.
    public struct Draft: Equatable, Sendable {
        public var activityId = ""
        public var name = ""
        public var kind = "single_session"
        public var measure = "sets"
        public var minSets = "1"
        public var requiredCount = "3"
        public var metricId = ""
        public var op = ">="
        public var targetValue = ""
        public var tagIds: [String] = []
        public var consecutive = false
        public var setAggregate = "each"
        public var tagMatch = "contains"
        public var rules: [Rule] = []

        public init() {}
    }

    public static func activeMetrics(_ activity: JSONValue?) -> [JSONValue] {
        (activity?["metric_definitions"]?.array ?? []).filter { $0["deleted_at"]?.string == nil && $0["is_active"]?.bool != false }
    }

    /// setAggregation.js yieldMetricIds: two or more tracked metrics, all multiplied.
    public static func yieldMetricIds(_ activity: JSONValue?) -> [String] {
        let metrics = (activity?["metric_definitions"]?.array ?? []).filter {
            $0["deleted_at"]?.string == nil && $0["is_active"]?.bool != false && $0["track_progress"]?.bool != false
        }
        guard metrics.count >= 2, metrics.allSatisfy({ $0["is_multiplicative"]?.bool != false }) else { return [] }
        return metrics.sorted {
            let (a, b) = ($0["sort_order"]?.number ?? 0, $1["sort_order"]?.number ?? 0)
            return a != b ? a < b : ($0["id"]?.string ?? "") < ($1["id"]?.string ?? "")
        }.compactMap { $0["id"]?.string }
    }

    public static func usesSets(_ activity: JSONValue?, condition: JSONValue? = nil) -> Bool {
        (activity?["has_sets"]?.bool ?? condition?["activity_has_sets"]?.bool) != false
    }

    /// inferOperator: a metric whose lower values are better defaults to "at most".
    public static func inferOperator(_ metric: JSONValue?) -> String {
        (metric?["fractal_metric"]?["higher_is_better"]?.bool ?? metric?["higher_is_better"]?.bool) == false ? "<=" : ">="
    }

    public static func createDraft(_ activity: JSONValue?, kind: String = "single_session") -> Draft {
        let first = activeMetrics(activity).first
        var draft = Draft()
        draft.activityId = activity?["id"]?.string ?? ""
        draft.kind = kind
        draft.measure = kinds.first { $0.value == kind }?.measures.first ?? "sets"
        draft.metricId = first?["id"]?.string ?? ""
        draft.op = inferOperator(first)
        if kind != "consistency", let first, let id = first["id"]?.string {
            draft.rules = [Rule(metricId: id, op: inferOperator(first), value: "")]
        }
        return draft
    }

    public static func toDraft(_ condition: JSONValue?) -> Draft? {
        guard let condition, condition.object != nil else { return nil }
        let text = { (value: JSONValue?) -> String in
            switch value {
            case .number(let number): ProgressAggregations.display(.number(number))
            case .string(let string): string
            default: ""
            }
        }
        var draft = Draft()
        draft.activityId = condition["activity_definition_id"]?.string ?? ""
        draft.name = condition["name"]?.string ?? ""
        draft.kind = condition["kind"]?.string ?? "single_session"
        draft.measure = condition["measure"]?.string ?? "sets"
        draft.minSets = text(condition["min_sets"].flatMap { $0.isNull ? nil : $0 } ?? .number(1))
        draft.requiredCount = text(condition["required_count"].flatMap { $0.isNull ? nil : $0 } ?? .number(3))
        draft.metricId = condition["metric_definition_id"]?.string ?? ""
        draft.op = condition["operator"]?.string ?? ">="
        draft.targetValue = text(condition["target_value"])
        draft.tagIds = (condition["tag_ids"]?.array ?? (condition["tags"]?.array ?? []).map { $0["id"] ?? .null }).compactMap(\.string)
        draft.consecutive = condition["consecutive"]?.bool ?? false
        draft.setAggregate = condition["set_aggregate"]?.string == "average" ? "average" : "each"
        draft.tagMatch = condition["tag_match"]?.string == "exact" ? "exact" : "contains"
        draft.rules = (condition["rules"]?.array ?? []).map {
            Rule(metricId: $0["metric_definition_id"]?.string ?? "", op: $0["operator"]?.string ?? ">=", value: text($0["value"]))
        }
        return draft
    }

    /// changeDraftKind: keeps what still applies.
    public static func changeKind(_ draft: Draft, to kind: String, activity: JSONValue?) -> Draft {
        let measures = kinds.first { $0.value == kind }?.measures ?? ["sets"]
        var next = draft
        next.kind = kind
        next.measure = measures.contains(draft.measure) ? draft.measure : measures[0]
        next.consecutive = kind == "consistency" ? draft.consecutive : false
        if next.measure == "sets", kind != "consistency", draft.rules.isEmpty { next.rules = createDraft(activity, kind: kind).rules }
        return next
    }

    /// changeDraftActivity: tags and the name survive; a yield measure survives where the new activity has one.
    public static func changeActivity(_ draft: Draft, to activity: JSONValue?) -> Draft {
        var fresh = createDraft(activity, kind: draft.kind)
        fresh.name = draft.name
        fresh.tagIds = draft.tagIds
        fresh.consecutive = draft.consecutive
        let keepsYield = (draft.measure == "yield" || (draft.measure == "set_yield" && usesSets(activity)))
            && !yieldMetricIds(activity).isEmpty
        if keepsYield {
            fresh.measure = draft.measure
            fresh.rules = []
        }
        return fresh
    }

    public static func averagesSets(_ draft: Draft) -> Bool {
        guard draft.setAggregate == "average" else { return false }
        if draft.measure == "set_yield" { return draft.kind == "single_session" }
        return draft.measure == "sets" && (draft.kind == "single_session" || draft.kind == "consistency")
    }

    static func number(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let value = Double(trimmed), value.isFinite, abs(value) <= maxValue else { return nil }
        return value
    }

    static func whole(_ text: String, max: Int) -> Int? {
        guard let value = number(text), value.rounded() == value, value >= 1, value <= Double(max) else { return nil }
        return Int(value)
    }

    /// validateConditionDraft: field errors, empty when it can be saved.
    public static func validate(_ draft: Draft, activity: JSONValue?) -> [String: String] {
        var errors: [String: String] = [:]
        guard let activity else { return ["activity": "Choose an activity in this fractal"] }
        let activityName = activity["name"]?.string ?? ""
        if draft.name.trimmingCharacters(in: .whitespaces).count > maxNameLength {
            errors["name"] = "Name must be at most \(maxNameLength) characters"
        }
        if draft.tagIds.count > maxTags { errors["tags"] = "Use at most \(maxTags) tags" }
        let metrics = Dictionary(activeMetrics(activity).compactMap { metric in metric["id"]?.string.map { ($0, metric) } },
                                 uniquingKeysWith: { first, _ in first })
        if draft.measure == "sets" {
            let averages = averagesSets(draft)
            if averages, !usesSets(activity) { errors["measure"] = "'\(activityName)' logs no sets to average" }
            if (draft.kind == "single_session" || averages) && draft.rules.isEmpty { errors["rules"] = "Add at least one metric rule" }
            if draft.rules.count > maxRules { errors["rules"] = "Use at most \(maxRules) metric rules" }
            var seen = Set<String>()
            for (index, rule) in draft.rules.enumerated() {
                if let metric = metrics[rule.metricId] {
                    let name = metric["name"]?.string ?? ""
                    if seen.contains(rule.metricId) {
                        errors["rule-\(index)"] = "'\(name)' appears in more than one rule"
                    } else if number(rule.value) == nil {
                        errors["rule-\(index)"] = "'\(name)' value must be a number"
                    }
                } else {
                    errors["rule-\(index)"] = "Rule \(index + 1) uses a metric this activity does not track"
                }
                seen.insert(rule.metricId)
            }
            let countsSets = usesSets(activity) && (draft.kind == "single_session" || !draft.rules.isEmpty)
            if countsSets, whole(draft.minSets, max: maxMinSets) == nil { errors["min_sets"] = "Sets must be between 1 and \(maxMinSets)" }
            if draft.kind == "consistency", whole(draft.requiredCount, max: maxRequiredCount) == nil {
                errors["required_count"] = "Times must be between 1 and \(maxRequiredCount)"
            }
        } else {
            if number(draft.targetValue) == nil { errors["target_value"] = "Total must be a number" }
            if (draft.measure == "yield" || draft.measure == "set_yield") && yieldMetricIds(activity).isEmpty {
                errors["measure"] = "'\(activityName)' has no yield (it needs two or more multiplied metrics)"
            } else if draft.measure == "set_yield", !usesSets(activity) {
                errors["measure"] = "'\(activityName)' logs no sets to measure yield per set"
            }
            if draft.measure == "set_yield", whole(draft.minSets, max: maxMinSets) == nil {
                errors["min_sets"] = "Sets must be between 1 and \(maxMinSets)"
            }
            if draft.measure == "metric", metrics[draft.metricId] == nil { errors["metric"] = "Choose a metric this activity tracks" }
        }
        return errors
    }

    /// buildConditionPayload: the API shape for a valid draft.
    public static func payload(_ draft: Draft) -> JSONValue {
        var fields: [String: JSONValue] = ["activity_definition_id": .string(draft.activityId), "kind": .string(draft.kind),
                                           "measure": .string(draft.measure)]
        let name = draft.name.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { fields["name"] = .string(name) }
        var seen = Set<String>()
        let tags = draft.tagIds.filter { seen.insert($0).inserted }
        if !tags.isEmpty { fields["tag_ids"] = .array(tags.map(JSONValue.string)) }
        if !tags.isEmpty, draft.tagMatch == "exact" { fields["tag_match"] = "exact" }
        let num = { (text: String) in JSONValue.number(Double(text.trimmingCharacters(in: .whitespaces)) ?? 0) }
        if draft.measure == "sets" {
            fields["rules"] = .array(draft.rules.map {
                ["metric_definition_id": .string($0.metricId), "operator": .string($0.op), "value": num($0.value)]
            })
            if draft.kind == "single_session" { fields["min_sets"] = num(draft.minSets) }
            if draft.kind == "consistency" {
                fields["required_count"] = num(draft.requiredCount)
                if draft.consecutive { fields["consecutive"] = true }
                if !draft.rules.isEmpty { fields["min_sets"] = num(draft.minSets) }
            }
            if averagesSets(draft) { fields["set_aggregate"] = "average" }
        } else {
            fields["operator"] = .string(draft.op)
            fields["target_value"] = num(draft.targetValue)
            if draft.measure == "metric" { fields["metric_definition_id"] = .string(draft.metricId) }
            if draft.measure == "set_yield" {
                fields["min_sets"] = num(draft.minSets)
                if averagesSets(draft) { fields["set_aggregate"] = "average" }
            }
        }
        return .object(fields)
    }

    // MARK: In words (goalConditionText.js)

    /// displayUnit: none when it only repeats the metric ("Count" reps).
    public static func displayUnit(name: String, unit: String) -> String {
        let trimmed = unit.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed.lowercased() == "count" || trimmed.lowercased() == name.trimmingCharacters(in: .whitespaces).lowercased() {
            return ""
        }
        return trimmed
    }

    static func format(_ value: JSONValue?) -> String {
        guard let value, let number = value.number ?? value.string.flatMap(Double.init), number.isFinite else { return "–" }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = number.rounded() == number ? 0 : 2
        return formatter.string(from: NSNumber(value: number)) ?? "\(number)"
    }

    static func describeRule(_ rule: JSONValue, activity: JSONValue?) -> String {
        let metric = activeMetrics(activity).first { $0["id"]?.string == rule["metric_definition_id"]?.string }
        let name = metric?["name"]?.string ?? rule["metric_name"]?.string ?? "Metric"
        let unit = displayUnit(name: name, unit: metric?["unit"]?.string ?? rule["unit"]?.string ?? "")
        let op = rule["operator"]?.string ?? ">="
        let blank = rule["value"] == nil || rule["value"]?.isNull == true || rule["value"]?.string == ""
        return "\(name) \(symbols[op] ?? op) \(blank ? "…" : format(rule["value"]))\(unit.isEmpty ? "" : " \(unit)")"
    }

    /// describeCondition: "Bench Press: at least 3 sets of Weight ≥ 225 lbs tagged strength within one session".
    public static func describe(_ condition: JSONValue?, activity: JSONValue? = nil) -> String {
        guard let condition, condition.object != nil else { return "" }
        let activityName = activity?["name"]?.string ?? condition["activity_name"]?.string ?? "Activity"
        let sets = usesSets(activity, condition: condition)
        let ruleText = (condition["rules"]?.array ?? []).map { describeRule($0, activity: activity) }.joined(separator: " and ")
        let op = condition["operator"]?.string ?? ">="
        let symbol = symbols[op] ?? op
        let averaged = condition["set_aggregate"]?.string == "average" && sets
        let minSets = Int(condition["min_sets"]?.number ?? Double(condition["min_sets"]?.string ?? "") ?? 1)
        let setCount = "at least \(max(minSets, 1)) \(max(minSets, 1) == 1 ? "set" : "sets")"
        let tagNames = (condition["tags"]?.array ?? []).compactMap { $0["name"]?.string }
        let hasTags = !(condition["tags"]?.array ?? condition["tag_ids"]?.array ?? []).isEmpty
        let tagged = tagNames.isEmpty ? "" : " \(condition["tag_match"]?.string == "exact" ? "tagged exactly" : "tagged") \(tagNames.joined(separator: ", "))"
        let fromSets = hasTags && sets ? " from sets\(tagged)" : tagged
        let kind = condition["kind"]?.string
        let measure = condition["measure"]?.string
        let target = format(condition["target_value"])
        var detail = ""
        switch (kind, measure) {
        case ("single_session", "set_yield"):
            detail = condition["set_aggregate"]?.string == "average"
                ? "average yield \(symbol) \(target) across \(setCount)\(tagged) within one session"
                : "\(setCount) of yield \(symbol) \(target)\(tagged) within one session"
        case ("single_session", "yield"):
            detail = "total yield \(symbol) \(target)\(fromSets) within one session"
        case ("single_session", _) where !sets:
            detail = "\(ruleText.isEmpty ? "…" : ruleText) within one session\(tagged)"
        case ("single_session", _) where averaged:
            detail = "average \(ruleText.isEmpty ? "…" : ruleText) across \(setCount)\(tagged) within one session"
        case ("single_session", _):
            detail = "\(setCount) of \(ruleText.isEmpty ? "…" : ruleText)\(tagged) within one session"
        case ("cumulative", "yield"):
            detail = "total yield \(symbol) \(target)\(fromSets) across sessions"
        case ("cumulative", _):
            let metric = activeMetrics(activity).first { $0["id"]?.string == condition["metric_definition_id"]?.string }
            let name = metric?["name"]?.string ?? condition["metric_name"]?.string ?? "total"
            let unit = displayUnit(name: name, unit: metric?["unit"]?.string ?? condition["metric_unit"]?.string ?? "")
            detail = "\(name) \(symbol) \(target)\(unit.isEmpty ? "" : " \(unit)") in total\(fromSets)"
        case ("consistency", _):
            let times = Int(condition["required_count"]?.number ?? Double(condition["required_count"]?.string ?? "") ?? 1)
            let streak = (condition["consecutive"]?.bool ?? false) && times > 1 ? " in a row" : ""
            var qualifier = hasTags && sets ? " with a set\(tagged)" : tagged
            if averaged { qualifier = " averaging \(ruleText.isEmpty ? "…" : ruleText) across \(setCount)\(tagged)" }
            else if !ruleText.isEmpty { qualifier = " with \(sets ? "\(setCount) of " : "")\(ruleText)\(tagged)" }
            detail = "\(max(times, 1)) \(times == 1 ? "session" : "sessions")\(streak)\(qualifier)"
        default:
            break
        }
        return "\(activityName): \(detail)"
    }

    /// describeProgress: "2 / 3 sets", "450 / 500".
    public static func describeProgress(_ progress: JSONValue?, condition: JSONValue?) -> String {
        guard let progress else { return "" }
        if progress["completion_condition"]?.string == "children" {
            return "\(Int(progress["children"]?["completed"]?.number ?? 0)) / \(Int(progress["children"]?["total"]?.number ?? 0)) child goals"
        }
        guard let condition, let current = progress["current"], !current.isNull else { return "" }
        let (now, required) = (format(current), format(progress["required"]))
        let kind = condition["kind"]?.string, measure = condition["measure"]?.string
        let average = condition["set_aggregate"]?.string == "average"
        let bests = progress["rule_bests"]?.array ?? []
        switch (kind, measure) {
        case ("single_session", "set_yield"):
            if average { return "Best average \(now) / \(required)" }
            return (condition["min_sets"]?.number ?? 1) > 1 ? "\(now) / \(required) sets" : "Top set \(now) / \(required)"
        case ("single_session", "sets") where average:
            if bests.count == 1, let best = bests[0]["best_average"], !best.isNull { return "Best average \(format(best)) / \(format(bests[0]["value"]))" }
            return progress["met"]?.bool == true ? "Met" : "\(Int(((progress["progress"]?.number ?? 0) * 100).rounded()))%"
        case ("single_session", "sets"):
            if usesSets(nil, condition: condition) { return "\(now) / \(required) sets" }
            if bests.count == 1, let best = bests[0]["best"], !best.isNull { return "Best \(format(best)) / \(format(bests[0]["value"]))" }
            return progress["met"]?.bool == true ? "Met" : "Not met yet"
        case ("consistency", _) where condition["consecutive"]?.bool == true:
            let best = progress["best_streak"]?.number
            let bestText = progress["met"]?.bool != true && best != nil && best! > (current.number ?? 0) ? " (best \(format(.number(best!))))" : ""
            return "\(now) / \(required) in a row\(bestText)"
        case ("consistency", _): return "\(now) / \(required) sessions"
        default: return "\(now) / \(required)"
        }
    }

    public static func describeSource(_ source: String?) -> String {
        switch source {
        case "condition": "Condition met"
        case "children": "All child goals complete"
        case "manual_override": "Completed manually (override)"
        case "manual": "Completed manually"
        default: ""
        }
    }
}
