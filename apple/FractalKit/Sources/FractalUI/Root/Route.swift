import FractalDesign
import FractalFeatures
import SwiftUI

/// Where the app can go. A screen not yet native (apple/PARITY.md) is the embedded mobile web at that path.
public enum Route: Hashable {
    case web(String)
    case goals(rootId: String)
    case sessions(rootId: String)
    case notes(rootId: String)
    case session(rootId: String, sessionId: String, instanceId: String? = nil)
    case programs(rootId: String)

    /// A web path, as the native screen when there is one: "/{root}/session/{id}?activityInstanceId=…"
    /// opens Session Detail; anything not yet native opens the embedded web.
    static func page(_ path: String) -> Route {
        let parts = path.split(separator: "?", maxSplits: 1)
        let segments = parts[0].split(separator: "/").map(String.init)
        let query = parts.count > 1 ? String(parts[1]) : ""
        let value = { (name: String) in
            query.split(separator: "&").first { $0.hasPrefix("\(name)=") }.map { String($0.dropFirst(name.count + 1)) }
        }
        if segments.count == 3, segments[1] == "session" {
            return .session(rootId: segments[0], sessionId: segments[2], instanceId: value("activityInstanceId"))
        }
        if segments.count == 2, segments[1] == "programs", query.isEmpty {
            return .programs(rootId: segments[0])
        }
        if segments.count == 2, segments[1] == "sessions", let quick = value("quickSessionId") {
            return .session(rootId: segments[0], sessionId: quick)
        }
        return .web(path)
    }
}

/// The embedded mobile web as a pushed screen, with the native back control above it.
struct WebScreen: View {
    let path: String

    var body: some View {
        EmbeddedWebView(path: path)
            .navigationTitle("")
            #if os(iOS)
            .toolbarBackground(Palette.header, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            #endif
    }
}
