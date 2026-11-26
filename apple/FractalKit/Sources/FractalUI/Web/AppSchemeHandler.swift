import Foundation
import UniformTypeIdentifiers
import WebKit

/// Serves the bundled web build (`client/dist`, copied into the app) at `app://localhost`, as the Mac
/// app serves it at `tauri://localhost`. WebKit treats the scheme as secure, so the page has what it
/// needs (randomUUID, IndexedDB, Web Locks). A path that isn't a file is a route: it gets index.html.
final class AppSchemeHandler: NSObject, WKURLSchemeHandler {
    nonisolated static let scheme = "app"
    nonisolated static let host = "localhost"
    let root: URL

    init(root: URL) { self.root = root }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, url.host == Self.host else {
            task.didFailWithError(URLError(.unsupportedURL))
            return
        }
        let file = Self.file(for: url.path, in: root)
        guard let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let type = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
            "Content-Type": type, "Content-Length": String(data.count),
            // Hashed assets never change; index.html must be read fresh so a new build's files are found.
            "Cache-Control": file.lastPathComponent == "index.html" ? "no-cache" : "public, max-age=31536000, immutable",
        ])!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}

    /// The bundled file for a path, never outside the bundle; routes get index.html.
    nonisolated static func file(for path: String, in root: URL) -> URL {
        let relative = path.split(separator: "/").filter { $0 != ".." && $0 != "." }.joined(separator: "/")
        let candidate = root.appending(path: relative).standardizedFileURL
        var isDirectory: ObjCBool = false
        if !relative.isEmpty, candidate.path.hasPrefix(root.standardizedFileURL.path),
           FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory), !isDirectory.boolValue {
            return candidate
        }
        return root.appending(path: "index.html")
    }
}
