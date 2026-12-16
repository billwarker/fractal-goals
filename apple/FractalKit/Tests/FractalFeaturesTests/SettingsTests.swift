import FractalAPI
import FractalSync
import Foundation
import Testing
@testable import FractalFeatures

@Suite("Settings, as the web's SettingsModal reads them")
struct SettingsTests {
    @Test func quotaRowsReadAsBuildQuotaRows() {
        let usage: JSONValue = [
            "resources": ["goals", "session_templates"],
            "labels": ["goals": "goals"],
            "usage": ["goals": 950, "session_templates": 2],
            "limits": ["goals": 1000, "session_templates": .null],
        ]
        #expect(SettingsModel.quotaRows(usage) == [
            .init(resource: "goals", label: "goals", used: 950, limit: 1000, percent: 95),
            .init(resource: "session_templates", label: "session templates", used: 2, limit: nil, percent: 0),
        ])
        #expect(SettingsModel.quotaRows(nil).isEmpty)
    }

    @Test func theActiveGoalWindowStaysBetweenOneAndNinetyDays() {
        #expect(SettingsModel.normalizeWindowDays("14") == 14)
        #expect(SettingsModel.normalizeWindowDays("0") == 1)
        #expect(SettingsModel.normalizeWindowDays("400") == 90)
        #expect(SettingsModel.normalizeWindowDays("") == 7)
        #expect(SettingsModel.normalizeWindowDays("12 days") == 12)
    }

    @MainActor @Test func hapticsDefaultsOnAndPersistsPerDevice() {
        let key = AppModel.hapticsKey
        let previous = UserDefaults.standard.object(forKey: key)
        defer {
            if let previous { UserDefaults.standard.set(previous, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        UserDefaults.standard.removeObject(forKey: key)
        let app = AppModel(configuration: APIConfiguration(baseURL: URL(string: "https://api.test")!, build: 1, deviceName: "iPhone"),
                           credentials: MemoryCredentialStore(), directory: FileManager.default.temporaryDirectory)
        let settings = SettingsModel(app: app, rootId: nil)
        #expect(settings.hapticsEnabled)
        #expect(AppModel.hapticsPreference)

        settings.hapticsEnabled = false
        #expect(!app.hapticsEnabled)
        #expect(!AppModel.hapticsPreference)

        app.hapticsEnabled = true
        #expect(settings.hapticsEnabled)
    }
}
