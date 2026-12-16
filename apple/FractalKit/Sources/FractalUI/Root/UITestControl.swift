import FractalAPI
import Observation
import SwiftUI

/// UI tests drive one running app instead of relaunching it for every recipe: under `--ui-testing`,
/// `fractalgoals://ui-test/open?path=/<root>/programs&theme=dark` starts the navigation again at that page,
/// closing whatever was open, and pins the theme. A launch can name the first page and theme too
/// (`FRACTAL_UI_START`, `FRACTAL_UI_THEME`). The app's recipe driver (apple/App/Sources/RecipeDriver.swift)
/// sends the same links from inside the app.
@MainActor @Observable
public final class UITestControl {
    public static let shared = UITestControl()
    public nonisolated static let enabled = ProcessInfo.processInfo.arguments.contains("--ui-testing")

    /// The page the navigation starts at: a web path, as `Route.page` reads it.
    private(set) var start: String?
    /// The theme UI tests pin, whatever the account has chosen.
    private(set) var theme: ColorScheme?
    /// Changes on each open, so the screens are built again from the start page.
    public private(set) var generation = 0

    private init() {
        guard Self.enabled else { return }
        let environment = ProcessInfo.processInfo.environment
        start = environment["FRACTAL_UI_START"].flatMap { $0.isEmpty ? nil : $0 }
        theme = environment["FRACTAL_UI_THEME"].map(Self.scheme)
    }

    /// Handles a UI-test link; false for any other link.
    @discardableResult
    public func handle(_ url: URL) -> Bool {
        guard Self.enabled, url.scheme == "fractalgoals", url.host == "ui-test", url.path == "/open" else { return false }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let value = { (name: String) in items.first { $0.name == name }?.value }
        if let theme = value("theme") { self.theme = Self.scheme(theme) }
        start = value("path").flatMap { $0.isEmpty ? nil : $0 }
        // The speed tests time a page from its link to its content (each page's `Perf.finish("page")`).
        Perf.mark("page", "page", start ?? "")
        generation += 1
        return true
    }

    private static func scheme(_ name: String) -> ColorScheme { name == "dark" ? .dark : .light }
}
