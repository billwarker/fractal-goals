import FractalAPI
import FractalFeatures
import Foundation

/// UI tests only (`--ui-testing`): the network as if it had dropped, so journeys can work offline and
/// then reconnect. The test runner posts a Darwin notification to switch it. Requests the recipes hold or
/// fail (UITestRequests) wait, or answer an error.
struct UITestNetworkTransport: HTTPTransport {
    let connectivity: Connectivity

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if connectivity.isForcedOffline { throw URLError(.notConnectedToInternet) }
        switch UITestRequests.shared.rule(for: request.url?.path ?? "") {
        case .fail:
            let response = HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!
            return (Data(#"{"error": "Test failure"}"#.utf8), response)
        case .hold:
            await UITestRequests.shared.wait()
        case .pass:
            break
        }
        return try await URLSession.shared.send(request)
    }
}

/// The recipes' network (tests/fixtures/surface_recipes.json `network`, `hold`, `fail`, `release`), as the web
/// runner routes it: a request whose path contains a held fragment waits until released, one containing a
/// failed fragment answers 500, so a screen's loading and error states can be captured.
final class UITestRequests: @unchecked Sendable {
    static let shared = UITestRequests()

    enum Rule { case pass, hold, fail }

    private let lock = NSLock()
    private var held: [String] = []
    private var failed: [String] = []
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func hold(_ fragment: String) { lock.withLock { held.append(fragment) } }
    /// Whether a recipe is holding requests: then a loading state is what it wants to see.
    var holding: Bool { lock.withLock { !held.isEmpty } }
    func fail(_ fragment: String) { lock.withLock { failed.append(fragment) } }

    /// No rules, and every held request on its way.
    func release() {
        let resumed = lock.withLock {
            defer { waiting = []; held = []; failed = [] }
            return waiting
        }
        resumed.forEach { $0.resume() }
    }

    func rule(for path: String) -> Rule {
        lock.withLock {
            if failed.contains(where: path.contains) { return .fail }
            return held.contains(where: path.contains) ? .hold : .pass
        }
    }

    /// Until released (at once if it already was).
    func wait() async {
        await withCheckedContinuation { continuation in
            let now = lock.withLock {
                if held.isEmpty { return true }
                waiting.append(continuation)
                return false
            }
            if now { continuation.resume() }
        }
    }
}

enum UITestNetwork {
    static let offline = "com.fractalgoals.uitest.offline"
    static let online = "com.fractalgoals.uitest.online"

    /// Follows the runner's offline and online notifications.
    static func listen(_ connectivity: Connectivity) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passRetained(connectivity).toOpaque()
        for name in [offline, online] {
            CFNotificationCenterAddObserver(center, observer, { _, observer, name, _, _ in
                guard let observer, let name else { return }
                let connectivity = Unmanaged<Connectivity>.fromOpaque(observer).takeUnretainedValue()
                connectivity.force(online: (name.rawValue as String) == UITestNetwork.offline ? false : nil)
            }, name as CFString, nil, .deliverImmediately)
        }
    }
}
