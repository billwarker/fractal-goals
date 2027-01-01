import Foundation

/// Canonical goal icon shapes with display labels and reflective quotes.
/// Mirrors `client/src/utils/goalIconCatalog.json` (checked by `tests/unit/test_goal_level_icons.py`).
public struct GoalIconShapeInfo: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let value: String
    public let label: String
    public let quote: String
    public var id: String { value }

    public init(value: String, label: String, quote: String) {
        self.value = value
        self.label = label
        self.quote = quote
    }
}

public enum GoalIconCatalog {
    public static let shapes: [GoalIconShapeInfo] = {
        guard
            let url = Bundle.module.url(forResource: "GoalIconCatalog", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let decoded = try? JSONDecoder().decode([GoalIconShapeInfo].self, from: data)
        else { return [] }
        return decoded
    }()

    public static func info(for value: String) -> GoalIconShapeInfo? {
        let normalized = normalize(value)
        return shapes.first { $0.value == normalized }
    }

    public static func normalize(_ value: String) -> String {
        switch value.lowercased() {
        case "twelvepointstar", "twelve-point-star": return "twelve-point-star"
        default: return value.lowercased()
        }
    }
}
