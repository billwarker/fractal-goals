import FractalDesign
import FractalFeatures
import SwiftUI

/// Where the app can go. A screen not yet native (apple/PARITY.md) is the embedded mobile web at that path.
public enum Route: Hashable {
    case web(String)
    case goals(rootId: String)
    /// Goals with one goal's detail open (`/goals?goal=`, optionally `&review=` to edit a review), or on a new
    /// review of it with `startReview`.
    case goal(rootId: String, goalId: String, reviewNoteId: String? = nil, startReview: Bool = false)
    case sessions(rootId: String)
    case notes(rootId: String)
    case session(rootId: String, sessionId: String, instanceId: String? = nil)
    case programs(rootId: String)
    /// Settings (components/modals/SettingsModal.jsx), inside a fractal or not.
    case settings(rootId: String?, section: String? = nil)
    /// Create Session (`/create-session`, `?source=` program, template or quick, `?activities=` preselected).
    case createSession(rootId: String, source: String? = nil, activities: [String] = [])
    /// Manage Activities (`/manage-activities`).
    case activities(rootId: String)
    /// Manage Session Templates (`/manage-session-templates`).
    case templates(rootId: String)
    /// Analytics (`/analytics`, optionally opening a saved view).
    case analytics(rootId: String, viewId: String? = nil)
    /// Programs showing one program (`/programs/{id}`).
    case program(rootId: String, programId: String)

    /// The pages the header's tabs switch between: they swap in place, as the web's router does, rather than
    /// stacking up.
    var isMainPage: Bool {
        switch self {
        case .goals, .sessions, .notes, .programs, .analytics: true
        default: false
        }
    }

    /// The fractal a main page belongs to (nil for the others).
    var mainPageRootId: String? {
        switch self {
        case .goals(let rootId), .sessions(let rootId), .notes(let rootId), .programs(let rootId): rootId
        case .analytics(let rootId, _): rootId
        default: nil
        }
    }

    /// A web path, as the native screen when there is one: "/{root}/session/{id}?activityInstanceId=…"
    /// opens Session Detail; anything not yet native opens the embedded web.
    static func page(_ path: String) -> Route {
        let parts = path.split(separator: "?", maxSplits: 1)
        let segments = parts[0].split(separator: "/").map(String.init)
        let query = parts.count > 1 ? String(parts[1]) : ""
        let value = { (name: String) in
            query.split(separator: "&").first { $0.hasPrefix("\(name)=") }.map { String($0.dropFirst(name.count + 1)) }
        }
        if let section = value("settings") {
            return .settings(rootId: segments.count >= 2 ? segments[0] : nil, section: section)
        }
        if segments.count == 3, segments[1] == "session" {
            return .session(rootId: segments[0], sessionId: segments[2], instanceId: value("activityInstanceId"))
        }
        if segments.count == 2, segments[1] == "programs", query.isEmpty {
            return .programs(rootId: segments[0])
        }
        if segments.count == 3, segments[1] == "programs" {
            return .program(rootId: segments[0], programId: segments[2])
        }
        if segments.count == 2, segments[1] == "goals" {
            if let goal = value("goal") { return .goal(rootId: segments[0], goalId: goal, reviewNoteId: value("review")) }
            return .goals(rootId: segments[0])
        }
        if segments.count == 2, segments[1] == "create-session" {
            let acts = (value("activities") ?? "").split(separator: ",").map(String.init).filter { !$0.isEmpty }
            return .createSession(rootId: segments[0], source: value("source"), activities: acts)
        }
        if segments.count == 2, segments[1] == "manage-activities" { return .activities(rootId: segments[0]) }
        if segments.count == 2, segments[1] == "manage-session-templates" { return .templates(rootId: segments[0]) }
        if segments.count == 2, segments[1] == "analytics" { return .analytics(rootId: segments[0], viewId: value("view") ?? value("dashboard")) }
        if segments.count == 2, segments[1] == "sessions", let quick = value("quickSessionId") {
            return .session(rootId: segments[0], sessionId: quick)
        }
        // Native screens: a link to them opens the screen, not the embedded web.
        if segments.count == 2, segments[1] == "sessions" { return .sessions(rootId: segments[0]) }
        if segments.count == 2, segments[1] == "notes" { return .notes(rootId: segments[0]) }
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
