import FractalAPI
import FractalDomain
import Foundation

/// The settings the web keeps per device (TimezoneContext's "fractal_timezone_preference",
/// ThemeContext's appearance and animated icons) and the appearance it also syncs to the account
/// (`user.preferences.appearance`, PATCH /auth/preferences).
extension AppModel {
    static let timeZoneKey = "fractal_timezone_preference"
    static let themeKey = "fractal_theme_preference"
    static let animatedIconsKey = "animatedIcons"
    public nonisolated static let hapticsKey = "fractal_haptics_enabled"

    /// "local" (this device's zone) or an IANA name.
    public var timeZonePreference: String {
        get { UserDefaults.standard.string(forKey: Self.timeZoneKey) ?? "local" }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.timeZoneKey)
            preferencesVersion += 1
        }
    }

    /// The zone every screen shows dates in.
    public var timeZone: TimeZone {
        _ = preferencesVersion
        let preference = timeZonePreference
        if preference != "local", let zone = TimeZone(identifier: preference) { return zone }
        return .current
    }

    public var themePreference: ThemePreference {
        get {
            _ = preferencesVersion
            guard let data = UserDefaults.standard.data(forKey: Self.themeKey),
                  let value = try? JSONDecoder().decode(JSONValue.self, from: data) else {
                return ThemePreference(mode: user?["preferences"]?["appearance"]?["mode"]?.string,
                                       darkFrom: user?["preferences"]?["appearance"]?["darkFrom"]?.string,
                                       lightFrom: user?["preferences"]?["appearance"]?["lightFrom"]?.string)
            }
            return ThemePreference(mode: value["mode"]?.string, darkFrom: value["darkFrom"]?.string, lightFrom: value["lightFrom"]?.string)
        }
        set {
            let value: JSONValue = ["mode": .string(newValue.mode.rawValue), "darkFrom": .string(newValue.darkFrom), "lightFrom": .string(newValue.lightFrom)]
            UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: Self.themeKey)
            preferencesVersion += 1
            // Synced to the account so other devices start from it (best effort, as on the web).
            Task { _ = try? await OnlineAction.send(self, "PATCH", "auth/preferences", body: ["preferences": ["appearance": value]]) }
        }
    }

    public var animatedIcons: Bool {
        get { _ = preferencesVersion; return UserDefaults.standard.object(forKey: Self.animatedIconsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.animatedIconsKey); preferencesVersion += 1 }
    }

    /// Haptic feedback, on unless this device turned it off (read off the main actor by `Haptics`).
    public nonisolated static var hapticsPreference: Bool {
        UserDefaults.standard.object(forKey: hapticsKey) as? Bool ?? true
    }

    public var hapticsEnabled: Bool {
        get { _ = preferencesVersion; return Self.hapticsPreference }
        set { UserDefaults.standard.set(newValue, forKey: Self.hapticsKey); preferencesVersion += 1 }
    }
}
