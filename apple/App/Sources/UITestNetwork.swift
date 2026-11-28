import FractalAPI
import FractalFeatures
import Foundation

/// UI tests only (`--ui-testing`): the network as if it had dropped, so journeys can work offline and
/// then reconnect. The test runner posts a Darwin notification to switch it.
struct UITestNetworkTransport: HTTPTransport {
    let connectivity: Connectivity

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if connectivity.isForcedOffline { throw URLError(.notConnectedToInternet) }
        return try await URLSession.shared.send(request)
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
