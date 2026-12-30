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
    /// GET /billing: the plan and when its subscription renews or ends. Nil while loading or when it can't be read.
    public private(set) var billing: JSONValue?
    public var usageRootIds: Set<String> = []
    public private(set) var devices: [JSONValue] = []
    public private(set) var storage: JSONValue?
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

    // MARK: AI Connections (AgentConnectionsPanel)

    /// The deployment's feature flags (useFeatureFlags): off unless the server says on.
    public private(set) var flags: [String: Bool] = [:]
    /// The AI products connected to the account; nil while loading.
    public private(set) var agentConnections: [JSONValue]?
    public private(set) var agentConnectionsFailure: String?
    /// The embedded assistant's providers and billing notice; nil while loading.
    public private(set) var embeddedProviders: JSONValue?
    public private(set) var embeddedProvidersFailed = false

    public func loadAgent() async {
        guard let api = app.account?.api else { return }
        async let flagsAnswer = try? api.get("feature-flags", as: JSONValue.self)
        async let providers = Self.result { try await api.get("agent/embedded/providers", as: JSONValue.self) }
        async let connections = Self.result { try await api.get("agent/connections", as: JSONValue.self) }
        flags = ((await flagsAnswer)?["flags"]?.object ?? [:]).compactMapValues(\.bool)
        switch await providers {
        case .success(let value): embeddedProviders = value; embeddedProvidersFailed = false
        case .failure: embeddedProvidersFailed = true
        }
        switch await connections {
        case .success(let value): agentConnections = value["items"]?.array ?? []; agentConnectionsFailure = nil
        case .failure(let error): agentConnectionsFailure = (error as? APIError)?.message ?? "Please try again."
        }
    }

    /// An async call's answer or its error (an async `Result(catching:)`, which older toolchains lack).
    private static func result<T: Sendable>(_ body: @Sendable () async throws -> T) async -> Result<T, any Error> {
        do { return .success(try await body()) } catch { return .failure(error) }
    }

    /// Revoking blocks the product's future access and stops queued work that hasn't run.
    public func revokeAgentConnection(_ id: String) async throws {
        _ = try await OnlineAction.send(app, "DELETE", "agent/connections/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)")
        if let api = app.account?.api, let answer = try? await api.get("agent/connections", as: JSONValue.self) {
            agentConnections = answer["items"]?.array ?? []
        }
    }

    /// The levels Goal Characteristics edits: all but Completed, which has colours of its own.
    public func goalLevels() -> [JSONValue] {
        app.goalLevels(rootId: rootId).levels.filter { $0["name"]?.string != "Completed" }
    }

    /// A level's changes, for this fractal when one is open (GoalLevelsContext sends `root_id`), else the defaults.
    public func updateLevel(_ levelId: String, fields: [String: JSONValue]) async throws {
        var body = fields
        if let rootId { body["root_id"] = .string(rootId) }
        _ = try await OnlineAction.send(app, "PUT", "goal-levels/\(levelId)", body: .object(body))
        await app.syncNow()
    }

    /// A level back to the system's characteristics.
    public func resetLevel(_ levelId: String) async throws {
        _ = try await OnlineAction.send(app, "DELETE", "goal-levels/\(levelId)")
        await app.syncNow()
    }

    /// Completed goals' colours: the account's, else the web's greens.
    public var completedColors: (primary: String, secondary: String, customized: Bool) {
        let preferences = user?["preferences"]
        let primary = preferences?["completed_primary_color"]?.string
        let secondary = preferences?["completed_secondary_color"]?.string
        return (primary ?? "#4caf50", secondary ?? "#2e7d32", primary != nil || secondary != nil)
    }

    /// Saves completed goals' colours to the account; nil clears one (back to the default).
    public func saveCompletedColors(_ colors: [String: JSONValue]) async throws {
        let updated = try await OnlineAction.send(app, "PATCH", "auth/preferences", body: ["preferences": .object(colors)])
        if let updated { app.updateUser(updated) }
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

    public var hapticsEnabled: Bool {
        get { app.hapticsEnabled }
        set { app.hapticsEnabled = newValue }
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

    /// PlanSection: the plan as billing has it, else the tier and status the usage or the signed-in user carries.
    public var plan: BillingPlan {
        let fallback: JSONValue = [
            "tier": .string(usage?["tier"]?.string ?? user?["membership_tier"]?.string ?? "free"),
            "subscription": ["status": .string(usage?["subscription_status"]?.string ?? user?["subscription_status"]?.string ?? "none")],
        ]
        let zone = app.timeZone
        return BillingPlan(billing ?? fallback) { Self.day($0, in: zone) }
    }

    /// formatDateValue(…, 'MMM D, YYYY', timezone).
    nonisolated static func day(_ iso: String, in zone: TimeZone) -> String {
        guard let date = ISO8601DateFormatter().date(from: iso) else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "MMM d, yyyy"
        return formatter.string(from: date)
    }

    public func loadAccount() async {
        billing = try? await app.account?.api.get("billing", as: JSONValue.self)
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
