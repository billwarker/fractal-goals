import FractalAPI
import FractalDesign
import Foundation

/// Goal levels and how a goal looks, as contexts/GoalLevelsContext.jsx resolves them: the effective level
/// for a fractal (the system's, then the user's own, then the fractal's overrides, by name, as
/// services/_goal_helpers.py builds them), and its colours adapted to the theme.
public struct GoalLevels: Sendable, Equatable {
    public let levels: [JSONValue]
    /// The user's completed-goal colours (Settings → Appearance).
    public let preferences: JSONValue?

    public init(levels: [JSONValue], preferences: JSONValue? = nil) {
        self.levels = levels
        self.preferences = preferences
    }

    /// Used when nothing is known yet: GoalLevelsContext's FALLBACK_LEVELS.
    public static let fallback: [JSONValue] = [
        ["name": "Ultimate Goal", "color": "#4f9cf9", "secondary_color": "#102235", "icon": "twelvePointStar"],
        ["name": "Long Term Goal", "color": "#3bc57c", "secondary_color": "#0f271c", "icon": "hexagon"],
        ["name": "Mid Term Goal", "color": "#f59f4d", "secondary_color": "#2c1d0f", "icon": "diamond"],
        ["name": "Short Term Goal", "color": "#8b6fff", "secondary_color": "#181329", "icon": "triangle"],
        ["name": "Immediate Goal", "color": "#ef6a6a", "secondary_color": "#301515", "icon": "circle"],
        ["name": "Completed", "color": "#3bc57c", "secondary_color": "#102417", "icon": "check"],
    ]

    static let fallbackColor = "#4caf50"

    /// The effective levels for `rootId`: the cached system list, the user's own, then the fractal's.
    public static func effective(system: [JSONValue], own: [JSONValue], rootId: String?) -> [JSONValue] {
        var byName: [String: JSONValue] = [:]
        var order: [String] = []
        let put = { (level: JSONValue) in
            guard let name = level["name"]?.string, level["deleted_at"]?.isNull ?? true else { return }
            if byName[name] == nil { order.append(name) }
            byName[name] = level
        }
        system.forEach(put)
        own.filter { $0["root_id"]?.string == nil }.forEach(put)
        if let rootId { own.filter { $0["root_id"]?.string == rootId }.forEach(put) }
        return order.compactMap { byName[$0] }
    }

    /// "LongTermGoal" → "Long Term Goal".
    static func spaced(_ name: String) -> String {
        var result = ""
        for character in name {
            if character.isUppercase, !result.isEmpty, result.last != " " { result.append(" ") }
            result.append(character)
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    func byId(_ id: String) -> JSONValue? { levels.first { $0["id"]?.string == id } }

    func byName(_ name: String) -> JSONValue? {
        levels.first { $0["name"]?.string == name }
            ?? Self.fallback.first { $0["name"]?.string == Self.spaced(name) || $0["name"]?.string == name }
    }

    /// resolveGoalLevel: the level embedded on the goal, then by id, by level name, by type.
    public func level(for goal: JSONValue) -> JSONValue? {
        let field = { (key: String) in goal[key] ?? goal["attributes"]?[key] }
        if let embedded = field("level"), embedded.object != nil { return embedded }
        if let id = field("level_id")?.string, let level = byId(id) { return level }
        if let name = field("level_name")?.string, let level = byName(name) { return level }
        if let type = field("type")?.string { return byName(Self.spaced(type)) ?? byName(type) }
        return nil
    }

    public func level(named type: String) -> JSONValue? { byName(Self.spaced(type)) ?? byName(type) }

    /// The stored colour, then adapted to the theme so it reads on its surfaces.
    public func color(for goal: JSONValue, dark: Bool) -> String {
        ThemeColors.adapt(storedColor(goal), dark: dark)
    }

    func storedColor(_ goal: JSONValue) -> String {
        if let color = goal["level"]?["color"]?.string { return color }
        if let id = goal["level_id"]?.string, let color = byId(id)?["color"]?.string { return color }
        if let name = goal["level_name"]?.string, let color = byName(name)?["color"]?.string { return color }
        return level(for: goal)?["color"]?.string ?? Self.fallbackColor
    }

    public func secondaryColor(for goal: JSONValue, dark: Bool) -> String {
        level(for: goal)?["secondary_color"]?.string ?? ThemeColors.adjustBrightness(color(for: goal, dark: dark), -0.6)
    }

    public func icon(for goal: JSONValue) -> String {
        if let custom = goal["icon"]?.string ?? goal["attributes"]?["icon"]?.string, !custom.isEmpty { return custom }
        if let icon = goal["level"]?["icon"]?.string { return icon }
        if let id = goal["level_id"]?.string, let icon = byId(id)?["icon"]?.string { return icon }
        if let name = goal["level_name"]?.string, let icon = byName(name)?["icon"]?.string { return icon }
        if let type = goal["type"]?.string, let icon = level(named: type)?["icon"]?.string { return icon }
        return "circle"
    }

    public func textColor(for goal: JSONValue, dark: Bool) -> String { ThemeColors.textColor(on: color(for: goal, dark: dark)) }

    /// The completed-goal colours: the user's choice, else the Completed level's.
    public func completedColor(dark: Bool) -> String {
        ThemeColors.adapt(preferences?["completed_primary_color"]?.string ?? Self.fallbackColor, dark: dark)
    }

    public func completedSecondaryColor(dark: Bool) -> String {
        preferences?["completed_secondary_color"]?.string ?? ThemeColors.adjustBrightness(completedColor(dark: dark), -0.6)
    }
}

/// goalHelpers.js getTypeDisplayName.
public func typeDisplayName(_ type: String?) -> String {
    let names = ["UltimateGoal": "Ultimate Goal", "LongTermGoal": "Long Term Goal", "MidTermGoal": "Mid Term Goal",
                 "ShortTermGoal": "Short Term Goal", "ImmediateGoal": "Immediate Goal", "Session": "Session"]
    guard let type else { return "" }
    return names[type] ?? type
}
