import FractalAPI
import FractalSync
import Foundation
import Observation

/// The app as a whole: who is signed in, their sync, and what the screens wait on.
@MainActor
@Observable
public final class AppModel {
    public enum Phase: Equatable {
        case starting
        case signedOut
        /// The first download, with how many records have arrived.
        case downloading(Int)
        case ready
        /// The server no longer accepts this build.
        case updateRequired
    }

    public private(set) var phase: Phase = .starting
    public private(set) var account: AccountSync?
    /// The signed-in user as the server described them.
    public private(set) var user: JSONValue?
    public private(set) var isOnline = true
    /// When the mirror last caught up with the server.
    public private(set) var syncedAt: Date?
    public private(set) var syncProblem: String?
    /// Queued changes the server hasn't saved, and refused ones awaiting review.
    public private(set) var pendingCount = 0
    public private(set) var rejectedCount = 0
    /// The message over the open page (Common/Toast.swift).
    public internal(set) var toast: Toast?
    /// Bumped when a device preference changes, so views reading them refresh.
    public internal(set) var preferencesVersion = 0
    /// Bumped when the fractal last opened changes (RecentFractal.swift).
    var recentRootVersion = 0
    /// The header's model for each fractal visited, shared by every page's header.
    @ObservationIgnored var headerModels: [String: HeaderModel] = [:]

    public let configuration: APIConfiguration
    public let api: APIClient
    let auth: AuthSession
    let directory: URL
    let connectivity: Connectivity
    private var polling: Task<Void, Never>?
    private var stateTask: Task<Void, Never>?

    public static let pollInterval: Duration = .seconds(15)

    public init(configuration: APIConfiguration, transport: any HTTPTransport = URLSession.shared,
                credentials: any CredentialStore, directory: URL, connectivity: Connectivity = Connectivity()) {
        self.configuration = configuration
        api = APIClient(configuration: configuration, transport: transport)
        auth = AuthSession(api: api, store: credentials)
        self.directory = directory
        self.connectivity = connectivity
        connectivity.onChange { [weak self] online in
            Task { @MainActor in
                self?.isOnline = online
                if online { await self?.syncNow() }
            }
        }
    }

    /// Follows the sign-in from launch on.
    public func start() {
        guard stateTask == nil else { return }
        stateTask = Task { [weak self] in
            guard let states = await self?.auth.states() else { return }
            for await state in states { await self?.follow(state) }
        }
    }

    private func follow(_ state: AuthSession.State) async {
        switch state {
        case .signedOut:
            stopPolling()
            if let previous = account?.userId { AccountSync.wipe(userId: previous, in: directory) }
            dropHeaders()
            account = nil
            user = nil
            phase = .signedOut
        case .signedIn(let userId):
            guard account?.userId != userId else { return }
            do {
                let connectivity = connectivity
                let sync = try AccountSync(
                    userId: userId, directory: directory, api: api.authenticated(by: auth),
                    isOnline: { connectivity.isOnline },
                    onEvent: { [weak self] _ in Task { @MainActor in await self?.refreshQueueCounts() } },
                    onProgress: { [weak self] progress in
                        Task { @MainActor in
                            if let downloaded = progress.downloaded, self?.phase != .ready { self?.phase = .downloading(downloaded) }
                        }
                    })
                dropHeaders()
                account = sync
                user = await auth.user
                phase = try sync.mirror.hasSynced ? .ready : .downloading(0)
                await syncNow()
                if phase != .ready, (try? sync.mirror.hasSynced) == true { phase = .ready }
            } catch {
                syncProblem = error.localizedDescription
            }
        }
    }

    public func signIn(identifier: String, password: String) async throws {
        try await auth.signIn(identifier: identifier, password: password)
    }

    public func signOut() async {
        await auth.signOut()
    }

    /// Sends what is waiting and reads what changed. Failures are shown, never thrown: the next sync retries.
    public func syncNow() async {
        guard let account else { return }
        let timing = Perf.begin("sync")
        defer { Perf.end(timing) }
        do {
            try await account.sync()
            if user == nil { user = await auth.user }
            await refreshSystemLevels(account)
            syncedAt = Date()
            syncProblem = nil
            if phase != .ready { phase = .ready }
        } catch let error as APIError where error.status == 426 {
            phase = .updateRequired
        } catch let error as APIError where error.status == nil {
            // No signal: the queue keeps everything, and the next sync tries again.
            syncProblem = nil
        } catch {
            syncProblem = (error as? APIError)?.message ?? error.localizedDescription
        }
        await refreshQueueCounts()
    }

    /// The system's goal levels aren't in the feed (only the user's own are), so they are read and kept.
    private func refreshSystemLevels(_ account: AccountSync) async {
        guard let levels = try? await account.api.get("goal-levels", as: JSONValue.self) else { return }
        try? account.mirror.cache("goal-levels", levels)
    }

    /// The effective levels for a fractal, from what this device holds.
    public func goalLevels(rootId: String?) -> GoalLevels {
        let system = ((try? account?.mirror.cached("goal-levels")) ?? nil)?.array ?? []
        let own = ((try? account?.mirror.entities("goal_level")) ?? []).map(\.data)
        return GoalLevels(levels: GoalLevels.effective(system: system, own: own, rootId: rootId),
                          preferences: user?["preferences"])
    }

    public func refreshQueueCounts() async {
        let ops = (try? await account?.log.ops()) ?? []
        pendingCount = ops.filter { $0.state == .pending }.count
        rejectedCount = ops.filter { $0.state == .rejected }.count
    }

    /// Syncs every 15 s while the app is in front, as the web polls while visible.
    public func startPolling() {
        guard polling == nil else { return }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                await self?.syncNow()
                try? await Task.sleep(for: Self.pollInterval)
            }
        }
    }

    public func stopPolling() {
        polling?.cancel()
        polling = nil
    }

    /// A change a screen makes. Saved on the device before this returns, then sent.
    @discardableResult
    public func submit(_ draft: OpDraft) async throws -> String {
        guard let account else { throw APIError(status: 401, message: "Not signed in", method: draft.method, path: draft.path) }
        let id = try await account.log.submit(draft)
        await refreshQueueCounts()
        return id
    }

    /// Signed in with this account and no network, for previews and snapshot tests.
    /// The signed-in user as the server answered a change to them (Settings → Privacy), when it's the same user.
    public func updateUser(_ updated: JSONValue) {
        guard updated["id"] != nil, updated["id"] == user?["id"] else { return }
        user = updated
    }

    package func preview(account: AccountSync, user: JSONValue) {
        self.account = account
        self.user = user
        phase = .ready
    }

    // MARK: For the embedded web app

    /// An access token for the embedded page, renewed when the one it had was refused.
    public func webSessionToken(after token: String?) async -> (token: String, user: JSONValue)? {
        do {
            let fresh = if let token { try await auth.renew(after: token) } else { try await auth.accessToken() }
            guard let fresh, let user = await auth.user ?? user else { return nil }
            return (fresh, user)
        } catch {
            return nil
        }
    }
}
