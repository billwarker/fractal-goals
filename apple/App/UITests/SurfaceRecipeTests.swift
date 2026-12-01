import XCTest

/// Runs tests/fixtures/surface_recipes.json in the app, as client/scripts/surface-recipes.mjs runs it on
/// mobile web: each recipe opens its page, takes its steps by accessible name, and records the surface that
/// opens (the element marked `parity.<surface>`) with screenshots. The app launches once, signed in from the
/// session the UI tests keep (UITestSession.swift); each recipe starts again at its page through the app's
/// UI-test open link, in each theme (`RECIPES_THEMES`, default light,dark). Runs only when
/// `TEST_RUNNER_RECIPES_DIR` names a folder; apple/scripts/surface-capture.sh drives it.
final class SurfaceRecipeTests: XCTestCase {
    struct Recipe: Decodable {
        struct Step: Decodable {
            struct Tap: Decodable {
                let button: String?
                let text: String?
                let day: String?
            }

            let tap: Tap
        }

        let id: String
        let open: String
        let steps: [Step]
        let surface: String
    }

    func testRunTheSurfaceRecipes() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let directory = environment["RECIPES_DIR"] else { throw XCTSkip("Set TEST_RUNNER_RECIPES_DIR to run") }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let file = try Data(contentsOf: root.appending(path: "tests/fixtures/surface_recipes.json"))
        let recipes = try JSONDecoder().decode([String: [Recipe]].self, from: Self.recipesOnly(file))["recipes"] ?? []
        let only = environment["RECIPES_ONLY"].flatMap { $0.isEmpty ? nil : Set($0.split(separator: ",").map(String.init)) }
        let themes = (environment["RECIPES_THEMES"] ?? environment["RECIPES_THEME"] ?? "light,dark").split(separator: ",").map(String.init)
        let chosen = recipes.filter { only?.contains($0.id) ?? true }
        guard let first = chosen.first, let firstTheme = themes.first else { return }
        // One launch for the whole run, signed in from the saved session: no sign-in, no fractal list.
        let app = XCUIApplication.showcase(theme: firstTheme, start: Self.page(first))
        for theme in themes {
            try run(chosen, theme: theme, in: app, to: URL(fileURLWithPath: directory).appending(path: theme))
        }
        app.terminate()
    }

    static func page(_ recipe: Recipe) -> String { "/sweep-showcase-root/\(recipe.open)" }

    private func run(_ recipes: [Recipe], theme: String, in app: XCUIApplication, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A run of some recipes (RECIPES_ONLY) updates theirs and keeps the rest.
        let resultsFile = folder.appending(path: "results.json")
        var results = (try? Data(contentsOf: resultsFile)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        for recipe in recipes {
            // Back to the recipe's page, with whatever the last recipe opened closed.
            app.openPage(Self.page(recipe), theme: theme)
            do {
                for step in recipe.steps { try tap(step.tap, in: app) }
                let surface = app.descendants(matching: .any)["parity.\(recipe.surface)"].firstMatch
                guard surface.waitForExistence(timeout: 5) else { throw Failure("no \(recipe.surface) opened") }
                Self.waitUntilStill { surface.value as? String ?? "\(surface.frame)" }
                // The panel's layout frame, which the marker reports as its value (SpecStyle.swift ParitySurface).
                let parts = (surface.value as? String)?.split(separator: ",").compactMap { Double($0) } ?? []
                let frame = parts.count == 4 ? CGRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3]) : surface.frame
                let screen = app.frame
                results[recipe.id] = ["x": frame.minX, "y": frame.minY, "width": frame.width, "height": frame.height,
                                      "screenWidth": screen.width, "screenHeight": screen.height]
                try XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appending(path: "\(recipe.id).screen.png"))
                try surface.screenshot().pngRepresentation.write(to: folder.appending(path: "\(recipe.id).png"))
            } catch {
                results[recipe.id] = ["error": "\(error)"]
            }
        }
        let data = try JSONSerialization.data(withJSONObject: results, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: resultsFile)
    }

    /// Waits until what `reading` reports stops changing (a sheet settling, a page scrolling), up to a couple of
    /// seconds, instead of a fixed sleep.
    static func waitUntilStill(_ reading: () -> String) {
        var last = reading()
        for _ in 0..<20 {
            usleep(100_000)
            let now = reading()
            if now == last { return }
            last = now
        }
    }

    /// The file's `recipes`, without its prose.
    static func recipesOnly(_ data: Data) throws -> Data {
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        return try JSONSerialization.data(withJSONObject: ["recipes": object["recipes"] ?? []])
    }

    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    private func tap(_ tap: Recipe.Step.Tap, in app: XCUIApplication) throws {
        let element: XCUIElement
        if let name = tap.button {
            element = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        } else if let name = tap.text {
            element = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        } else if tap.day == "today" {
            let formatter = DateFormatter()
            formatter.dateFormat = "EEEE, MMMM d"
            element = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", formatter.string(from: Date()))).firstMatch
        } else {
            throw Failure("unknown step")
        }
        guard element.waitForExistence(timeout: 10) else { throw Failure("nothing to tap for \(tap)") }
        // Into view first, as the web runner's taps scroll: drag its row sideways, or the page up.
        let screen = app.frame
        for _ in 0..<4 {
            let centre = CGPoint(x: element.frame.midX, y: element.frame.midY)
            if screen.insetBy(dx: 8, dy: 60).contains(centre) { break }
            let row = app.coordinate(withNormalizedOffset: .zero)
            if centre.x > screen.maxX - 8 || centre.x < 8 {
                let y = min(max(centre.y, 80), screen.maxY - 80)
                let from = row.withOffset(CGVector(dx: screen.width * (centre.x > screen.midX ? 0.8 : 0.2), dy: y))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: centre.x > screen.midX ? -screen.width * 0.6 : screen.width * 0.6, dy: 0)))
            } else {
                let from = row.withOffset(CGVector(dx: screen.midX, dy: screen.height * (centre.y > screen.midY ? 0.75 : 0.3)))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: centre.y > screen.midY ? -screen.height * 0.4 : screen.height * 0.4)))
            }
            Self.waitUntilStill { "\(element.frame)" }
        }
        // At its centre, as a finger would: an element.tap() that finds it "not hittable" (under a sheet
        // still settling) ends the whole run instead of this recipe.
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
}
