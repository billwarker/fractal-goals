import Foundation

/// A case file from tests/fixtures/, shared with the server and the web client.
func fixture(_ name: String) throws -> Any {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: root.appending(path: "tests/fixtures/\(name)"))
    return try JSONSerialization.jsonObject(with: data)
}

func cases(_ name: String, key: String = "cases") throws -> [[String: Any]] {
    let loaded = try fixture(name)
    if let list = loaded as? [[String: Any]] { return list }
    return ((loaded as? [String: Any])?[key] as? [[String: Any]]) ?? []
}
