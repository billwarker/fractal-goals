/// Tag names as the catalog compares them. Mirrors services/activity_tags.py and
/// client/src/utils/tagNames.js, over tests/fixtures/tag_name_normalization_cases.json.
public enum TagNames {
    /// Runs of whitespace become one space; leading and trailing whitespace goes.
    public static func canonical(_ value: String?) -> String {
        (value ?? "").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    public static func normalized(_ value: String?) -> String { canonical(value).lowercased() }

    /// The catalog tag a typed name would collide with, if any (archived tags included).
    public static func find<Tag>(_ tags: [Tag], named name: String, by tagName: (Tag) -> String?) -> Tag? {
        let wanted = normalized(name)
        guard !wanted.isEmpty else { return nil }
        return tags.first { normalized(tagName($0)) == wanted }
    }
}
