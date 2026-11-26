import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Where the API is and who is calling it. Every request names the app and its build, so the server
/// can refuse an outdated one (426) and attribute its changes (`X-Client-Instance`) in the change log.
public struct APIConfiguration: Sendable {
    public var baseURL: URL
    public var platform: String
    public var build: Int
    public var instance: String
    public var deviceName: String

    public init(baseURL: URL, platform: String = "ios", build: Int, instance: String = UUID().uuidString.lowercased(),
                deviceName: String) {
        self.baseURL = baseURL
        self.platform = platform
        self.build = build
        self.instance = instance
        self.deviceName = deviceName
    }
}

/// Sends one request. URLSession in the app; a fake in tests.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

extension URLSession: HTTPTransport {
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

/// Supplies the bearer token, and a fresh one when the server refused the last.
public protocol AccessTokenProvider: Sendable {
    func accessToken() async throws -> String?
    /// The server answered 401 to `token`. Returns a renewed token to retry with, or nil.
    func renew(after token: String) async throws -> String?
}

/// A request that failed. `status` is nil when there was no answer at all (no signal, a timeout).
public struct APIError: Error, Sendable, Equatable {
    public var status: Int?
    public var code: String?
    public var message: String
    public var method: String
    public var path: String
    public var body: Data?
    public var retryAfter: String?
    /// No answer because the server took too long (rather than no signal).
    public var timedOut: Bool

    public init(status: Int?, code: String? = nil, message: String, method: String, path: String, body: Data? = nil,
                retryAfter: String? = nil, timedOut: Bool = false) {
        self.status = status
        self.code = code
        self.message = message
        self.method = method
        self.path = path
        self.body = body
        self.retryAfter = retryAfter
        self.timedOut = timedOut
    }

    /// The JSON body's own fields, for errors that carry more than a code (`active_session`, say).
    public var details: [String: JSONValue] {
        guard let body, case .object(let fields)? = try? JSONDecoder().decode(JSONValue.self, from: body) else { return [:] }
        return fields
    }
}

public struct APIResponse: Sendable {
    public var status: Int
    public var data: Data
    /// The server's clock when it answered, for correcting the times this device records.
    public var serverDate: Date?
    public var retryAfter: String?
}

public final class APIClient: Sendable {
    public let configuration: APIConfiguration
    private let transport: any HTTPTransport
    private let tokens: (any AccessTokenProvider)?
    private let timeout: TimeInterval

    public init(configuration: APIConfiguration, transport: any HTTPTransport, tokens: (any AccessTokenProvider)? = nil,
                timeout: TimeInterval = 15) {
        self.configuration = configuration
        self.transport = transport
        self.tokens = tokens
        self.timeout = timeout
    }

    /// The same client with a token provider (the session that signs in is built from a client without one).
    public func authenticated(by tokens: any AccessTokenProvider) -> APIClient {
        APIClient(configuration: configuration, transport: transport, tokens: tokens, timeout: timeout)
    }

    /// Sends `method path` (relative to `/api`) and returns the answer, or throws `APIError` for anything not 2xx.
    /// A 401 is retried once with a renewed token.
    public func request(_ method: String, _ path: String, body: Data? = nil, headers: [String: String] = [:],
                        query: [String: String] = [:]) async throws -> APIResponse {
        var token = try await tokens?.accessToken()
        var renewed = false
        while true {
            let response = try await send(method, path, body: body, headers: headers, query: query, token: token)
            if response.status == 401, let tokens, let sent = token, !renewed {
                renewed = true
                guard let fresh = try await tokens.renew(after: sent) else { throw failure(response, method, path) }
                token = fresh
                continue
            }
            guard (200..<300).contains(response.status) else { throw failure(response, method, path) }
            return response
        }
    }

    public func get<Value: Decodable>(_ path: String, query: [String: String] = [:], as type: Value.Type = Value.self)
        async throws -> Value {
        try JSONDecoder().decode(Value.self, from: try await request("GET", path, query: query).data)
    }

    public func send<Body: Encodable, Value: Decodable>(_ method: String, _ path: String, _ body: Body,
                                                       as type: Value.Type = Value.self) async throws -> Value {
        let data = try JSONEncoder().encode(body)
        return try JSONDecoder().decode(Value.self, from: try await request(method, path, body: data).data)
    }

    private func send(_ method: String, _ path: String, body: Data?, headers: [String: String],
                      query: [String: String], token: String?) async throws -> APIResponse {
        var components = URLComponents(url: configuration.baseURL.appending(path: "api").appending(path: path),
                                       resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var request = URLRequest(url: components.url!, timeoutInterval: timeout)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        request.setValue(configuration.platform, forHTTPHeaderField: "X-Client-Platform")
        request.setValue(String(configuration.build), forHTTPHeaderField: "X-Client-Build")
        request.setValue(configuration.instance, forHTTPHeaderField: "X-Client-Instance")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        do {
            let (data, http) = try await transport.send(request)
            return APIResponse(status: http.statusCode, data: data, serverDate: Self.date(http),
                               retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw APIError(status: nil, message: error.localizedDescription, method: method, path: path,
                           timedOut: (error as? URLError)?.code == .timedOut)
        }
    }

    private func failure(_ response: APIResponse, _ method: String, _ path: String) -> APIError {
        let fields = (try? JSONDecoder().decode(ErrorBody.self, from: response.data))
        return APIError(status: response.status, code: fields?.code,
                        message: fields?.error ?? HTTPURLResponse.localizedString(forStatusCode: response.status),
                        method: method, path: path, body: response.data, retryAfter: response.retryAfter)
    }

    private static func date(_ response: HTTPURLResponse) -> Date? {
        guard let value = response.value(forHTTPHeaderField: "Date") else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: value)
    }

    private struct ErrorBody: Decodable {
        var error: String?
        var code: String?
    }
}
