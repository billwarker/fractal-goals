import FractalAPI
import Foundation
import Synchronization
@testable import FractalSync

/// Answers requests from a closure and remembers them, in place of the network.
final class FakeServer: HTTPTransport {
    struct Sent: Sendable {
        var method: String
        var path: String
        var query: [String: String]
        var headers: [String: String]
        var body: JSONValue?
    }

    typealias Answer = @Sendable (Sent) throws -> (Int, JSONValue)
    private let state: Mutex<(answer: Answer, sent: [Sent])>

    init(_ answer: @escaping Answer = { _ in (200, [:]) }) { state = Mutex((answer, [])) }

    var sent: [Sent] { state.withLock { $0.sent } }
    func answer(_ answer: @escaping Answer) { state.withLock { $0.answer = answer } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        let path = String(url.path.dropFirst("/api/".count))
        let sent = Sent(method: request.httpMethod ?? "GET", path: path,
                        query: Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") }),
                        headers: request.allHTTPHeaderFields ?? [:],
                        body: try request.httpBody.map { try JSONDecoder().decode(JSONValue.self, from: $0) })
        let answer = state.withLock { state in
            state.sent.append(sent)
            return state.answer
        }
        let (status, body) = try answer(sent)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: [:])!
        return (try body.data(), response)
    }
}

struct Offline: Error {}

func client(_ server: FakeServer) -> APIClient {
    APIClient(configuration: APIConfiguration(baseURL: URL(string: "https://api.test")!, build: 1, instance: "phone-1",
                                              deviceName: "Test iPhone"),
              transport: server)
}

/// A clock tests move by hand.
final class TestClock: Sendable {
    private let current = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
    var now: Date { current.withLock { $0 } }
    func advance(_ seconds: TimeInterval) { current.withLock { $0 = $0.addingTimeInterval(seconds) } }
}
