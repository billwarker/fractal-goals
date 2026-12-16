import Foundation

/// The fractal last opened (pages/Selection.jsx's `fractal_recent_root_id:<user id>`): the selection screen's
/// logo shows it. Kept here, observed, so every place that opens a fractal (a card, the header's switcher, a new
/// fractal, a link) moves the logo at once.
extension AppModel {
    var recentRootKey: String? { account.map { "fractal_recent_root_id:\($0.userId)" } }

    public var recentRootId: String? {
        _ = recentRootVersion
        return recentRootKey.flatMap { UserDefaults.standard.string(forKey: $0) }
    }

    /// Remembers `rootId` as the fractal last opened (nil forgets it).
    public func rememberRecentRoot(_ rootId: String?) {
        guard let key = recentRootKey, rootId != recentRootId else { return }
        if let rootId { UserDefaults.standard.set(rootId, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        recentRootVersion += 1
    }
}
