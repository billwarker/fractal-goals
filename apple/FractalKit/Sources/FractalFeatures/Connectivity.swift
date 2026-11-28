import Foundation
import Network
import Synchronization

/// Whether the device has a route to the network. The queue waits while it hasn't, and every return of
/// signal starts a sync.
public final class Connectivity: Sendable {
    private let monitor = NWPathMonitor()
    private let state = Mutex((online: true, forced: Bool?.none, listeners: [UUID: @Sendable (Bool) -> Void]()))

    public init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard self?.state.withLock({ $0.forced }) == nil else { return }
            self?.update(path.status == .satisfied)
        }
        monitor.start(queue: DispatchQueue(label: "com.fractalgoals.connectivity"))
    }

    deinit { monitor.cancel() }

    public var isOnline: Bool { state.withLock { $0.online } }

    /// Calls `listener` on every change. Returns a token to stop with.
    @discardableResult
    public func onChange(_ listener: @escaping @Sendable (Bool) -> Void) -> UUID {
        let id = UUID()
        state.withLock { $0.listeners[id] = listener }
        return id
    }

    /// Holds the connection up or down regardless of the network (UI tests take the app offline with it);
    /// nil follows the network again.
    public func force(online: Bool?) {
        state.withLock { $0.forced = online }
        update(online ?? (monitor.currentPath.status == .satisfied))
    }

    public var isForcedOffline: Bool { state.withLock { $0.forced == false } }

    public func stop(_ id: UUID) { _ = state.withLock { $0.listeners.removeValue(forKey: id) } }

    private func update(_ online: Bool) {
        let listeners = state.withLock { state -> [@Sendable (Bool) -> Void] in
            guard state.online != online else { return [] }
            state.online = online
            return Array(state.listeners.values)
        }
        listeners.forEach { $0(online) }
    }
}
