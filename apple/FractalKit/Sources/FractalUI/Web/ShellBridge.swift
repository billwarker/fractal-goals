import FractalAPI
import FractalFeatures
import Foundation
import WebKit

/// Answers the embedded page's `__FRACTAL_SHELL__.invoke(command, args)` (client/src/platform/index.js).
/// The app owns the sign-in: the page gets access tokens, never the refresh token.
@MainActor
final class ShellBridge: NSObject, WKScriptMessageHandlerWithReply {
    static let name = "shell"

    let model: AppModel
    let queue: ShellQueue
    let openExternal: (URL) -> Void
    let share: (URL) -> Void

    init(model: AppModel, queue: ShellQueue, openExternal: @escaping (URL) -> Void, share: @escaping (URL) -> Void) {
        self.model = model
        self.queue = queue
        self.openExternal = openExternal
        self.share = share
    }

    /// What the page finds before any of its scripts run.
    static func script(model: AppModel) -> String {
        let configuration = model.configuration
        let shell: [String: Any] = [
            "platform": configuration.platform,
            "build": configuration.build,
            "apiUrl": configuration.baseURL.appending(path: "api").absoluteString,
            "appUrl": configuration.baseURL.absoluteString,
            "deviceName": configuration.deviceName,
            "ownsSession": true,
            "capabilities": [String](),
        ]
        let json = String(data: try! JSONSerialization.data(withJSONObject: shell, options: [.sortedKeys]), encoding: .utf8)!
        return """
        (() => {
            if (window.top !== window || location.protocol !== '\(AppSchemeHandler.scheme):') return;
            const shell = \(json);
            Object.defineProperty(window, '__FRACTAL_SHELL__', {
                value: Object.freeze({
                    ...shell,
                    invoke: (command, args) => window.webkit.messageHandlers.\(name).postMessage({ command, args: args ?? {} }),
                }),
            });
        })();
        """
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        // Only the app's own pages may ask; embedded players and previews may not.
        guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.scheme == AppSchemeHandler.scheme,
              let body = message.body as? [String: Any], let command = body["command"] as? String else {
            replyHandler(nil, "Not allowed")
            return
        }
        let args = body["args"] as? [String: Any] ?? [:]
        Task { @MainActor in
            do {
                replyHandler(try await self.answer(command, args), nil)
            } catch {
                replyHandler(nil, error.localizedDescription)
            }
        }
    }

    private func answer(_ command: String, _ args: [String: Any]) async throws -> Any? {
        let string = { (key: String) in args[key] as? String }
        switch command {
        case "session_token":
            guard let session = await model.webSessionToken(after: string("after")) else { return NSNull() }
            return ["access_token": session.token, "user": try JSONSerialization.jsonObject(with: session.user.data())]
        case "session_end":
            // The server refused the page's token: the app's own renewal decides whether the session is over.
            await model.syncNow()
            return NSNull()
        case "sign_out":
            await model.signOut()
            return NSNull()
        case "open_external":
            if let url = string("url").flatMap(URL.init(string:)), ["https", "http", "mailto"].contains(url.scheme) {
                openExternal(url)
            }
            return NSNull()
        case "save_file":
            guard let name = string("name"), let content = string("content") else { return false }
            let file = FileManager.default.temporaryDirectory.appending(path: (name as NSString).lastPathComponent)
            try Data(content.utf8).write(to: file, options: .atomic)
            share(file)
            return true
        case "queue_all":
            return try queue.all(try required(string("userId")))
        case "queue_put":
            try queue.put(try required(string("userId")), try required(string("opId")), try required(string("value")))
            return NSNull()
        case "queue_delete":
            try queue.delete(try required(string("userId")), try required(string("opId")))
            return NSNull()
        case "queue_clear":
            try queue.clear(try required(string("userId")))
            return NSNull()
        default:
            throw ShellError.unknown(command)
        }
    }

    private func required(_ value: String?) throws -> String {
        guard let value else { throw ShellError.missingArgument }
        return value
    }

    enum ShellError: LocalizedError {
        case unknown(String)
        case missingArgument
        var errorDescription: String? {
            switch self {
            case .unknown(let command): "The app has no \(command) command"
            case .missingArgument: "A required argument is missing"
            }
        }
    }
}
