import FractalAPI
import SwiftUI

/// The main pages (Goals, Sessions, Notes, Programs, Analytics), kept once visited and shown one at a time, as
/// the web's router swaps its outlet: switching shows the page as it was, at once, with nothing built again.
/// The header's tabs switch here (`switchMainPage`), so the navigation stack under them never moves.
struct MainPages: View {
    let make: (Route) -> AnyView
    @State private var visited: [Route]
    @State private var shown: Route

    init(route: Route, make: @escaping (Route) -> AnyView) {
        self.make = make
        _visited = State(initialValue: [route])
        _shown = State(initialValue: route)
    }

    var body: some View {
        ZStack {
            ForEach(visited, id: \.self) { page in
                let current = page == shown
                make(page)
                    .opacity(current ? 1 : 0)
                    .allowsHitTesting(current)
                    .accessibilityHidden(!current)
                    .environment(\.mainPageShown, current)
            }
        }
        .environment(\.switchMainPage) { next in
            if visited.contains(next) {
                // Already built and current: on screen with the next frame (speed tests time it).
                DispatchQueue.main.async { Perf.finish("page") }
            } else {
                visited.append(next)
            }
            shown = next
        }
    }
}

private struct MainPageShownKey: EnvironmentKey {
    static let defaultValue = true
}

private struct SwitchMainPageKey: EnvironmentKey {
    nonisolated(unsafe) static let defaultValue: ((Route) -> Void)? = nil
}

extension EnvironmentValues {
    /// Whether the main page a view is on is the one showing; the others are kept, invisible.
    var mainPageShown: Bool {
        get { self[MainPageShownKey.self] }
        set { self[MainPageShownKey.self] = newValue }
    }

    /// Shows another main page in place (MainPages), when the screen is one.
    var switchMainPage: ((Route) -> Void)? {
        get { self[SwitchMainPageKey.self] }
        set { self[SwitchMainPageKey.self] = newValue }
    }
}
