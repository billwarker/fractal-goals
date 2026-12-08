import FractalAPI
import FractalDomain
import Foundation
import Observation

/// SettingsModal at phone width (components/settings/): General (time zone, theme, this fractal's
/// progress settings), Account (password, email, devices, export, deletion) and Cloud Storage. Account and
/// storage changes are direct requests on the web too, so they need a connection.
@MainActor
@Observable
public final class SettingsModel {
    public let rootId: String?
    public private(set) var usage: JSONValue?
    public var usageRootIds: Set<String> = []
    public private(set) var devices: [JSONValue] = []
    public private(set) var storage: JSONValue?
    public private(set) var aiConnections: [JSONValue] = []
    public private(set) var onboarding: JSONValue?
    let app: AppModel

    public init(app: AppModel, rootId: String?) {
        self.app = app
        self.rootId = rootId
    }

    public static let sections: [(id: String, label: String, summary: String)] = [
        ("general", "General", "Timezone, theme and this fractal"),
        ("styling", "Goal Characteristics", "Levels, colours and icons"),
        ("account", "Account", "Membership, sign-in and your data"),
        ("ai-connections", "AI Connections", "Assistants that can use Fractal"),
        ("storage", "Cloud Storage", "Where your media is kept"),
        ("getting-started", "Getting Started", "Your onboarding checklist"),
        ("sync", "Sync", "Pending and refused changes on this device"),
    ]

    /// The account's fractals, in the order the fractal list shows them (as /fractals returns them).
    public var fractals: [SelectionModel.Fractal] {
        let all = (try? app.account?.mirror.entities("goal")) ?? []
        return all.filter { ($0.data["attributes"]?["parent_id"] ?? .null).isNull }
            .map(SelectionModel.fractal)
            .sorted { ($0.createdAt ?? .distantPast, $0.id) < ($1.createdAt ?? .distantPast, $1.id) }
    }

    public func goalLevels() -> [JSONValue] {
        app.goalLevels(rootId: rootId).levels
    }

    public func updateLevel(_ levelId: String, fields: [String: JSONValue]) async throws {
        _ = try await OnlineAction.send(app, "PUT", "goal-levels/\(levelId)", body: .object(fields))
        await app.syncNow()
    }

    public func loadAIConnections() async {
        guard let api = app.account?.api else { return }
        if let res = try? await api.get("ai/connections", as: JSONValue.self) {
            aiConnections = res["connections"]?.array ?? res.array ?? []
        }
    }

    public func createAIConnection(name: String, provider: String, apiKey: String) async throws {
        _ = try await OnlineAction.send(app, "POST", "ai/connections", body: [
            "name": .string(name), "provider": .string(provider), "api_key": .string(apiKey),
        ])
        await loadAIConnections()
    }

    public func deleteAIConnection(_ id: String) async throws {
        _ = try await OnlineAction.send(app, "DELETE", "ai/connections/\(id)")
        await loadAIConnections()
    }

    public func loadOnboarding() async {
        guard let api = app.account?.api else { return }
        let query = rootId.map { ["root_id": $0] } ?? [:]
        onboarding = try? await api.get("auth/onboarding", query: query, as: JSONValue.self)
    }

    public func updateOnboarding(_ fields: [String: JSONValue]) async throws {
        _ = try await OnlineAction.send(app, "PATCH", "auth/onboarding", body: .object(fields))
        await loadOnboarding()
    }

    public var user: JSONValue? { app.user }

    // MARK: General

    public var timeZonePreference: String {
        get { app.timeZonePreference }
        set { app.timeZonePreference = newValue }
    }

    public var theme: ThemePreference {
        get { app.themePreference }
        set { app.themePreference = newValue }
    }

    public var animatedIcons: Bool {
        get { app.animatedIcons }
        set { app.animatedIcons = newValue }
    }

    /// PrivacySettings: product analytics are shared unless the account turned them off
    /// (usePageViewTelemetry.js usageAnalyticsAllowed).
    public var usageAnalytics: Bool { user?["preferences"]?["usage_analytics"]?.bool != false }

    public func setUsageAnalytics(_ allowed: Bool) async throws {
        let updated = try await OnlineAction.send(app, "PATCH", "auth/preferences", body: ["preferences": ["usage_analytics": .bool(allowed)]])
        if let updated { app.updateUser(updated) }
    }

    /// The fractal's `progress_settings`, from its root goal.
    public private(set) var progressSettings: JSONValue?

    public func loadGeneral() async {
        guard let rootId, let mirror = app.account?.mirror else { return }
        let root = try? await mirror.entity("goal", id: rootId)?.data
        progressSettings = (root?["attributes"]?["progress_settings"] ?? root?["progress_settings"]).nonNull
    }

    /// normalizeActiveGoalWindowDays (useFlowTreeMetrics.js): whole days from 1 to 90, 7 when unreadable.
    nonisolated public static func normalizeWindowDays(_ value: String?) -> Int {
        let digits = (value ?? "").trimmingCharacters(in: .whitespaces).prefix { $0.isNumber || $0 == "-" }
        return max(1, min(Int(digits) ?? 7, 90))
    }

    public var activeGoalWindowDays: Int {
        Self.normalizeWindowDays(progressSettings?["active_goal_window_days"]?.number.map { String(Int($0)) })
    }

    /// Saves progress settings on the root goal (useRootProgressSettings), merged over the current ones.
    public func saveProgress(_ changes: [String: JSONValue]) async throws {
        guard let rootId else { return }
        var next = progressSettings?.object ?? [:]
        next.merge(changes) { $1 }
        _ = try await OnlineAction.send(app, "PUT", "\(rootId)/goals/\(rootId)", body: ["progress_settings": .object(next)])
        progressSettings = .object(next)
    }

    // MARK: Account

    public struct QuotaRow: Equatable, Sendable {
        public let resource: String
        public let label: String
        public let used: Int
        public let limit: Int?
        public let percent: Int
    }

    /// buildQuotaRows (settingsModalUtils.js): each resource's use against the plan's limit.
    nonisolated public static func quotaRows(_ usage: JSONValue?) -> [QuotaRow] {
        guard let usage else { return [] }
        let resources = usage["resources"]?.array?.compactMap(\.string) ?? usage["usage"]?.object?.keys.sorted() ?? []
        return resources.map { resource in
            let used = Int(usage["usage"]?[resource]?.number ?? 0)
            let limit = usage["limits"]?[resource]?.number.map { Int($0) }
            let percent = limit.map { $0 > 0 ? min(100, Int((Double(used) / Double($0) * 100).rounded())) : 0 } ?? 0
            return QuotaRow(resource: resource, label: usage["labels"]?[resource]?.string ?? resource.replacingOccurrences(of: "_", with: " "),
                            used: used, limit: limit, percent: percent)
        }
    }

    public var quotaRows: [QuotaRow] { Self.quotaRows(usage) }

    public func loadAccount() async {
        await reloadUsage()
        let answer: JSONValue? = try? await OnlineAction.send(app, "GET", "auth/devices")
        devices = answer.flatMap { $0.array ?? $0["devices"]?.array } ?? []
    }

    public func reloadUsage() async {
        guard let api = app.account?.api else { return }
        let query: [String: String] = usageRootIds.isEmpty ? [:] : ["root_ids": usageRootIds.sorted().joined(separator: ",")]
        usage = try? await api.get("auth/account/usage", query: query, as: JSONValue.self)
    }

    /// Changing the password signs out every other device; this phone signs in again with it.
    public func changePassword(current: String, new: String) async throws {
        _ = try await OnlineAction.send(app, "PUT", "auth/account/password",
                                        body: ["current_password": .string(current), "new_password": .string(new)])
        await app.signOut()
    }

    public func changeEmail(_ email: String, password: String) async throws {
        _ = try await OnlineAction.send(app, "PUT", "auth/account/email", body: ["email": .string(email), "password": .string(password)])
    }

    public func revoke(device id: String) async throws {
        _ = try await OnlineAction.send(app, "DELETE", "auth/devices/\(id)")
        await loadAccount()
    }

    public func signOutEverywhere() async throws {
        _ = try await OnlineAction.send(app, "POST", "auth/sessions/revoke", body: [:])
        await app.signOut()
    }

    /// The account's data as JSON, to save as a file.
    public func export(password: String) async throws -> Data {
        let answer = try await OnlineAction.send(app, "POST", "auth/account/export", body: ["password": .string(password)])
        return try JSONEncoder().encode(answer ?? [:])
    }

    public func scheduleDeletion(password: String) async throws -> String {
        let answer = try await OnlineAction.send(app, "DELETE", "auth/account", body: ["password": .string(password), "confirmation": "DELETE"])
        return answer?["message"]?.string ?? "Account deletion scheduled."
    }

    public func cancelDeletion() async throws {
        _ = try await OnlineAction.send(app, "DELETE", "auth/account/deletion")
    }

    // MARK: Cloud storage

    /// The Privacy Policy on the web, which Cloud Storage's limits link to.
    public var privacyURL: URL { app.configuration.baseURL.appending(path: "privacy") }

    /// The storage connections read: what it holds, whether it's still asking, and the server's refusal.
    private var storageRead: CachedRead?
    public var storageLoading: Bool { storageRead?.loading ?? true }
    public var storageFailure: String? { storageRead?.failure }

    public func loadStorage() async {
        let read = storageRead ?? Media.connections(app)
        storageRead = read
        await read.load()
        storage = read.value
    }

    /// The provider's consent page (the web's `connect` with `native: true`).
    public func consentURL(_ provider: String) async throws -> URL? {
        let answer = try await OnlineAction.send(app, "POST", "storage/\(provider)/connect", body: ["native": true])
        return answer?["url"]?.string.flatMap(URL.init(string:))
    }

    /// The address consent ended on: its code completes the connection; otherwise it carries the result.
    public func finishConnecting(_ provider: String, callback: URL) async throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let value = { (name: String) in items.first { $0.name == name }?.value }
        var result = value("result") ?? "cancelled"
        if let code = value("code") {
            let answer = try await OnlineAction.send(app, "POST", "storage/\(provider)/complete",
                                                     body: ["state": .string(value("state") ?? ""), "code": .string(code)])
            result = answer?["result"]?.string ?? "connected"
        }
        await loadStorage()
        return result
    }

    public func disconnect(_ provider: String) async throws {
        _ = try await OnlineAction.send(app, "DELETE", "storage/\(provider)/connection")
        await loadStorage()
    }

    public func setDestination(_ provider: String) async throws {
        _ = try await OnlineAction.send(app, "PUT", "storage/upload-destination", body: ["provider": .string(provider)])
        await loadStorage()
    }
}
