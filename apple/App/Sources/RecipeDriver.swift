#if DEBUG
import FractalAPI
import FractalFeatures
import FractalUI
import Darwin
import UIKit

/// Debug builds launched with `--ui-testing --recipes` run tests/fixtures/surface_recipes.json themselves, as
/// client/scripts/surface-recipes.mjs runs it on mobile web: each recipe opens its page (UITestControl's open
/// link), takes its steps by accessible name through the app's own accessibility tree (activating a control as
/// VoiceOver's double-tap does), and records the surface that opens (the element marked `parity.<surface>`)
/// with screenshots. No UI-test runner reading the app from outside, so a recipe takes a fraction of a second.
/// apple/scripts/surface-capture.sh drives it: `RECIPES_FILE`, `RECIPES_DIR`, `RECIPES_THEMES`, `RECIPES_ONLY`;
/// it writes `<theme>/results.json` and the screenshots, as SurfaceRecipeTests does, then `done`.
/// SurfaceRecipeTests stays as the check that real taps reach the same surfaces.
@MainActor
enum RecipeDriver {
    static var requested: Bool { ProcessInfo.processInfo.arguments.contains("--recipes") }

    struct Recipe: Decodable {
        /// One of the file's steps (its `vocabulary`): the one key it has says what it does.
        struct Step: Decodable {
            /// What a tap or press reaches.
            struct Target: Decodable {
                let button: String?
                let text: String?
                let day: String?
            }

            struct Field: Decodable {
                let field: String
                let text: String?
            }

            struct Toggle: Decodable { let name: String }
            struct Select: Decodable {
                let picker: String
                let option: String
            }

            struct Scroll: Decodable { let to: String }

            let tap: Target?
            let hold: String?
            let fail: String?
            let release: Bool?
            let press: Target?
            let type: Field?
            let clear: Field?
            let focus: Field?
            let blur: Bool?
            let toggle: Toggle?
            let select: Select?
            let scroll: Scroll?
            /// Records what's open now as `<id>#<checkpoint>`: the recipe's surface, or the step's own.
            let checkpoint: String?
            let surface: String?
            let region: String?
        }

        let id: String
        let open: String
        let steps: [Step]
        let surface: String
        let region: String?
        /// "signed-out" signs out before the recipe and signs back in afterward.
        let session: String?
        /// "none" closes parity-extras.mjs's running "Circuit practice" session while the recipe runs.
        let running: String?
        /// Requests held or failed from before the page opens.
        let network: Network?

        struct Network: Decodable {
            let hold: [String]?
            let fail: [String]?
        }

        var kind: String { Recipe.marker(surface, region) }

        /// The marker's kind: an overlay's (`parity.modal`), or a page region's (`parity.region.<name>`).
        static func marker(_ surface: String, _ region: String?) -> String {
            surface == "region" ? "region.\(region ?? "")" : surface
        }
    }

    static let showcaseRootId = "00000000-0000-4000-8000-000000000001"

    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    static func run(model: AppModel) async {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["RECIPES_DIR"], let file = environment["RECIPES_FILE"] else { return }
        let directory = URL(fileURLWithPath: path)
        defer { try? Data().write(to: directory.appending(path: "done")) }
        enableAccessibility()
        do {
            let recipes = try load(URL(fileURLWithPath: file))
            let only = environment["RECIPES_ONLY"].flatMap { $0.isEmpty ? nil : Set($0.split(separator: ",").map(String.init)) }
            let themes = (environment["RECIPES_THEMES"] ?? "light,dark").split(separator: ",").map(String.init)
            try await signedIn(model)
            for theme in themes {
                try await run(recipes.filter { only?.contains($0.id) ?? true }, theme: theme, to: directory.appending(path: theme), model: model)
            }
            // Keep the showcase session signed in for subsequent runs if the last recipe was signed-out.
            if model.phase != .ready { try? await signedIn(model) }
        } catch {
            try? Data("\(error)".utf8).write(to: directory.appending(path: "error.txt"))
        }
    }

    private static func load(_ file: URL) throws -> [Recipe] {
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any] ?? [:]
        let recipes = try JSONSerialization.data(withJSONObject: object["recipes"] ?? [])
        return try JSONDecoder().decode([Recipe].self, from: recipes)
    }

    /// Signed in as the showcase account (the saved session when it still works), and the mirror downloaded.
    private static func signedIn(_ model: AppModel) async throws {
        try await until(seconds: 30, "the app to start") { model.phase != .starting }
        // Synced once, so a session the server no longer knows shows now, not halfway through the recipes.
        if model.phase == .ready { await model.syncNow() }
        if model.phase == .signedOut {
            // A loaded CI runner can answer the first sign-in slower than a request's timeout: ask again on a
            // timeout rather than lose the whole run.
            for attempt in 1...3 {
                do {
                    try await model.signIn(identifier: "sweep_admin", password: "SweepAdmin123!")
                    break
                } catch let error as APIError where error.timedOut && attempt < 3 {
                    continue
                }
            }
        }
        try await until(seconds: 120, "the first download") { model.phase == .ready }
    }

    /// `RECIPES_DUMP=1` writes the elements each recipe's page shows, and what showed when one failed, for writing
    /// and fixing recipes.
    private static let dump = ProcessInfo.processInfo.environment["RECIPES_DUMP"] == "1"

    private static func describe(_ elements: [NSObject]) -> String {
        elements.map { element in
            let frame = element.accessibilityFrame.integral
            let button = kind(of: element).map { "\($0) " } ?? ""
            return "\(button)\(element.accessibilityLabel ?? "")\(identifier(element).map { " #\($0)" } ?? "") @\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))×\(Int(frame.height))"
        }.joined(separator: "\n")
    }

    private static func run(_ recipes: [Recipe], theme: String, to folder: URL, model: AppModel) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A run of some recipes (RECIPES_ONLY) updates theirs and keeps the rest.
        let resultsFile = folder.appending(path: "results.json")
        var results = (try? Data(contentsOf: resultsFile)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        for recipe in recipes {
            var key = recipe.id
            do {
                UITestRequests.shared.release()
                recipe.network?.hold?.forEach(UITestRequests.shared.hold)
                recipe.network?.fail?.forEach(UITestRequests.shared.fail)
                let page = recipe.open.hasPrefix("/") ? recipe.open : "/\(Self.showcaseRootId)/\(recipe.open)"
                if recipe.session == "signed-out" {
                    try await openSignedOut(page, theme: theme, surfaceKind: recipe.kind, model: model)
                } else {
                    // A saved session another server's database doesn't know signs the app out once it syncs.
                    if model.phase != .ready { try await signedIn(model) }
                    // Signed in first: after a signed-out recipe there's no account to close the session with.
                    if recipe.running == "none" { await setCircuitPractice(open: false, model: model) }
                    do {
                        try await open(page, theme: theme)
                    } catch where model.phase != .ready {
                        // Signed out on the way (a sync the server refused the saved session for): in again, and once more.
                        try await signedIn(model)
                        try await open(page, theme: theme)
                    }
                }
                if dump { try describe(elements()).write(to: folder.appending(path: "\(recipe.id).before.txt"), atomically: true, encoding: .utf8) }
                for step in recipe.steps {
                    if let checkpoint = step.checkpoint {
                        key = "\(recipe.id)#\(checkpoint)"
                        let kind = step.surface.map { Recipe.marker($0, step.region) } ?? recipe.kind
                        results[key] = try await capture(kind, as: key, to: folder)
                        // Captured: a later step's failure is the recipe's.
                        key = recipe.id
                    } else {
                        try await perform(step)
                    }
                }
                key = recipe.id
                results[key] = try await capture(recipe.kind, as: key, to: folder)
                UITestRequests.shared.release()
                if recipe.running == "none" { await setCircuitPractice(open: true, model: model) }
            } catch {
                results[key] = ["error": "\(error)"]
                // What was on screen when it failed, before reopening the running session navigates away.
                if dump { try? describe(elements()).write(to: folder.appending(path: "\(recipe.id).failed.txt"), atomically: true, encoding: .utf8) }
                UITestRequests.shared.release()
                if recipe.running == "none" { await setCircuitPractice(open: true, model: model) }
            }
        }
        let data = try JSONSerialization.data(withJSONObject: results, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: resultsFile)
    }

    /// What's open now (the surface marked `parity.<kind>`), measured and captured as `key`.
    private static func capture(_ kind: String, as key: String, to folder: URL) async throws -> [String: Any] {
        var frame = try await surface(kind)
        // Inline loading states ("Loading usage…") cleared first, as the web runner waits for them, unless the
        // recipe holds requests to see one.
        if !UITestRequests.shared.holding {
            try? await until(seconds: 5, "loading to finish") {
                !visibleTexts(of: kind, in: frame).contains { $0.hasPrefix("Loading") || $0.contains(", Loading") }
            }
            frame = try await surface(kind)
        }
        let screen = window?.bounds ?? .zero
        var said: [String] = []
        let contents = await parts(of: kind, in: frame, texts: &said)
        // `#` would end a URL in the report (surface-recipes.mjs fileName).
        let file = key.replacingOccurrences(of: "#", with: "~")
        if let image = screenshot() {
            try image.pngData()?.write(to: folder.appending(path: "\(file).screen.png"))
            try crop(image, to: frame)?.pngData()?.write(to: folder.appending(path: "\(file).png"))
        }
        return ["x": frame.minX, "y": frame.minY, "width": frame.width, "height": frame.height,
                "screenWidth": screen.width, "screenHeight": screen.height, "parts": contents, "texts": said]
    }

    /// Everything the surface says on screen now (each element's label), for the web's messages to be found in.
    private static func visibleTexts(of surfaceKind: String, in surface: CGRect) -> [String] {
        let all = hostedElements()
        guard let marker = topmostMarker(of: surfaceKind, in: all) else { return [] }
        let own = marker.panel.map { panel in all.filter { $0.panels.contains { $0 === panel } } } ?? all.filter { $0.host === marker.host }
        return own.map(\.element).compactMap { element in
            let frame = element.accessibilityFrame
            guard surface.contains(CGPoint(x: frame.midX, y: frame.midY)), let label = element.accessibilityLabel, !label.isEmpty else { return nil }
            return label
        }
    }

    // MARK: Steps

    private static func perform(_ step: Recipe.Step) async throws {
        // A finger on another control ends the typing, as a click blurs the web's field: the keyboard goes,
        // and the sheet is measured at its own height.
        if step.tap != nil || step.press != nil || step.toggle != nil || step.select != nil {
            await endEditing()
        }
        if let target = step.tap { return try await tap(target) }
        if let fragment = step.hold { return UITestRequests.shared.hold(fragment) }
        if let fragment = step.fail { return UITestRequests.shared.fail(fragment) }
        if step.release == true { return UITestRequests.shared.release() }
        if let target = step.press { return try await press(target) }
        if let field = step.type {
            let responder = try await focus(field.field)
            // Key by key, as the web runner types, so what reacts to each keystroke (hints, search) does.
            for character in field.text ?? "" {
                responder.insertText(String(character))
                await Task.yield()
            }
            return
        }
        if let field = step.clear {
            let responder = try await focus(field.field)
            if let input = responder as? UITextInput, let all = input.textRange(from: input.beginningOfDocument, to: input.endOfDocument) {
                input.selectedTextRange = all
            }
            if responder.hasText { responder.deleteBackward() }
            return
        }
        if let field = step.focus { _ = try await focus(field.field); return }
        if step.blur == true {
            await endEditing()
            return
        }
        if let toggle = step.toggle {
            let name = toggle.name
            // A switch or checkbox, or a segment of tabs (a button the web draws as a radio), as the XCUITest
            // runner finds it.
            return try await activate("the toggle \(name)") {
                !$0.accessibilityTraits.isDisjoint(with: [.toggleButton, .button]) && named($0, startingWith: name)
            }
        }
        if let select = step.select {
            try await tap(.init(button: select.picker, text: nil, day: nil))
            // The menu's option: the last match, as the menu is drawn over the page that may hold the same text.
            let option = select.option
            return try await activate("the option \(option)", last: true) { named($0, startingWith: option) }
        }
        if let scroll = step.scroll {
            let text = scroll.to
            var found: NSObject?
            try await until(seconds: 10, "something reading \(text)") {
                found = elements().first { named($0, startingWith: text) }
                return found != nil
            }
            if let element = found { scrollIntoView(element) }
            return
        }
        throw Failure("unknown step")
    }

    /// Whether any of an element's texts (a row reads as "Name, detail") starts with `prefix`, ignoring case.
    private static func named(_ element: NSObject, startingWith prefix: String) -> Bool {
        (element.accessibilityLabel ?? "").components(separatedBy: ", ")
            .contains { $0.lowercased().hasPrefix(prefix.lowercased()) }
    }

    /// The text field (or text view, or search field) named or showing the placeholder `name`, focused, and the
    /// responder typing goes to.
    private static func focus(_ name: String) async throws -> UIResponder & UIKeyInput {
        let isField: (NSObject) -> Bool = { element in
            guard element is UITextField || element is UITextView || element.accessibilityTraits.contains(.searchField) else { return false }
            return named(element, startingWith: name) || ((element as? UITextField)?.placeholder ?? "").lowercased().hasPrefix(name.lowercased())
        }
        var found: NSObject?
        try await until(seconds: 10, "the field \(name)") {
            found = elements().first(where: isField)
            return found != nil
        }
        guard let element = found else { throw Failure("no field \(name)") }
        scrollIntoView(element)
        if !((element as? UIResponder)?.becomeFirstResponder() ?? false) { _ = activate(element) }
        var responder: UIResponder?
        try await until(seconds: 2, "the field \(name) to take the keyboard") {
            responder = firstResponder()
            return responder is UIKeyInput
        }
        guard let input = responder as? UIResponder & UIKeyInput else { throw Failure("\(name) took no typing") }
        return input
    }

    /// The view editing now, if any.
    private static func firstResponder() -> UIResponder? {
        func walk(_ view: UIView) -> UIView? {
            if view.isFirstResponder { return view }
            for child in view.subviews { if let found = walk(child) { return found } }
            return nil
        }
        return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .lazy.compactMap(walk).first
    }

    /// A long press. In-process there is no finger: the element's menu action (a context menu's "Show menu"),
    /// which is what VoiceOver offers for it. RECIPES_RUNNER=xcuitest holds a real finger down.
    private static func press(_ target: Recipe.Step.Target) async throws {
        let match = try matcher(target)
        var found: NSObject?
        try await until(seconds: 10, "something to press for \(target)") {
            found = elements().first(where: match)
            return found != nil
        }
        guard let element = found,
              let action = element.accessibilityCustomActions?.first(where: { $0.name.range(of: "menu", options: .caseInsensitive) != nil })
        else { throw Failure("\(target) has no menu action to press in-process; run it with RECIPES_RUNNER=xcuitest") }
        if let handler = action.actionHandler {
            _ = handler(action)
        } else if let receiver = action.target as? NSObject {
            _ = receiver.perform(action.selector, with: action)
        }
    }

    /// Finds the first (or `last`) element matching, into view, and activates it.
    private static func activate(_ what: String, last: Bool = false, _ match: @escaping (NSObject) -> Bool) async throws {
        var found: NSObject?
        try await until(seconds: 10, what) {
            found = last ? elements().last(where: match) : elements().first(where: match)
            return found != nil
        }
        if let element = found { scrollIntoView(element) }
        found = (last ? elements().last(where: match) : elements().first(where: match)) ?? found
        guard let element = found, activate(element) else { throw Failure("couldn't activate \(what)") }
    }

    /// What a tap or press's target names, as a test on an element.
    private static func matcher(_ target: Recipe.Step.Target) throws -> (NSObject) -> Bool {
        if let name = target.button {
            return { $0.accessibilityTraits.contains(.button) && ($0.accessibilityLabel ?? "").hasPrefix(name) }
        } else if let name = target.text {
            // A row's texts read as one element here ("Activity, Create a reusable…"), where XCUITest also
            // sees each text: any of its parts may start with the name.
            return { ($0.accessibilityLabel ?? "").components(separatedBy: ", ").contains { $0.hasPrefix(name) } }
        } else if target.day == "today" {
            let formatter = DateFormatter()
            formatter.dateFormat = "EEEE, MMMM d"
            let today = formatter.string(from: Date())
            return { ($0.accessibilityLabel ?? "").hasPrefix(today) }
        }
        throw Failure("unknown step")
    }

    /// Closes or re-opens parity-extras.mjs's "Circuit practice" session so Create Session recipes don't redirect to it.
    private static func setCircuitPractice(open: Bool, model: AppModel) async {
        guard let account = model.account else { return }
        if let session = (try? account.mirror.entities("session"))?.first(where: { $0.data["name"]?.string == "Circuit practice" }) {
            let body: JSONValue = ["completed": .bool(!open)]
            _ = try? await account.api.request("PUT", "\(Self.showcaseRootId)/sessions/\(session.id)", body: try? body.data())
            await model.syncNow()
        }
    }

    /// Signs out, pins the theme, and waits for the signed-out screen's surface to appear.
    private static func openSignedOut(_ path: String, theme: String, surfaceKind: String, model: AppModel) async throws {
        var link = URLComponents(string: "fractalgoals://ui-test/open")!
        link.queryItems = [URLQueryItem(name: "path", value: path), URLQueryItem(name: "theme", value: theme)]
        UITestControl.shared.handle(link.url!)
        if model.phase != .signedOut {
            await model.signOut()
            try await until(seconds: 10, "the app to sign out") { model.phase == .signedOut }
        }
        try await until(seconds: 10, "the signed-out \(surfaceKind)") {
            elements().contains { identifier($0) == "parity.\(surfaceKind)" }
        }
        await untilSteady { elements().count }
    }

    /// Back to a page, with whatever the last recipe opened closed, once its screens are built.
    private static func open(_ path: String, theme: String) async throws {
        var link = URLComponents(string: "fractalgoals://ui-test/open")!
        link.queryItems = [URLQueryItem(name: "path", value: path), URLQueryItem(name: "theme", value: theme)]
        let generation = "\(UITestControl.shared.generation + 1)"
        UITestControl.shared.handle(link.url!)
        do {
            try await until(seconds: 15, "the page \(path)") {
                let all = elements()
                // A fractal's pages once their header is up; the fractal list has none.
                return all.contains { identifier($0) == "ui-test.page" && $0.accessibilityValue == generation }
                    && (path == "/" || all.contains { $0.accessibilityLabel == "Switch fractal" })
            }
            // Then until it has filled in: data arriving after the page shows (a program's blocks) adds elements.
            await untilSteady { elements().count }
        } catch {
            let seen = elements().prefix(25).map { "\(identifier($0) ?? "-")|\($0.accessibilityLabel ?? "-")|\($0.accessibilityValue ?? "-")" }
            throw Failure("\(error); saw \(elements().count): \(seen.joined(separator: "; "))")
        }
    }

    /// The first control (or, for `text`, element) whose accessible name starts with the step's, in the
    /// accessibility tree's order as XCUITest's `firstMatch` takes it, activated.
    private static func tap(_ tap: Recipe.Step.Target) async throws {
        let match = try matcher(tap)
        var found: NSObject?
        try await until(seconds: 10, "something to tap for \(tap)") {
            found = elements().first(where: match)
            return found != nil
        }
        // Into view, then where it will stay (a sheet it sits in may still be sliding up), then found again:
        // scrolling builds SwiftUI's elements anew.
        if let element = found { scrollIntoView(element) }
        var last = CGRect.null
        try? await until(seconds: 2, "it to settle") {
            let frame = elements().first(where: match)?.accessibilityFrame ?? .null
            defer { last = frame }
            return frame == last && !frame.isNull
        }
        found = elements().first(where: match) ?? found
        guard let element = found, activate(element) else {
            let candidates = elements().filter(match).map { "\($0.accessibilityLabel ?? "")@\(Int($0.accessibilityFrame.minX)),\(Int($0.accessibilityFrame.minY))" }
            var scrolls: [String] = []
            func find(_ view: UIView) {
                if let scroll = view as? UIScrollView {
                    scrolls.append("\(type(of: scroll)) \(scroll.convert(CGRect(origin: .zero, size: scroll.contentSize), to: nil).integral) off \(scroll.contentOffset)")
                }
                view.subviews.forEach(find)
            }
            window.map(find)
            throw Failure("couldn't activate \(tap) (matches: \(candidates.joined(separator: "; "))) scrolls: \(scrolls.joined(separator: "; "))")
        }
    }

    /// Activates an element as a finger on its centre would: itself when it's a control, otherwise the smallest
    /// element under that point that takes the tap (the row a text sits in).
    private static func activate(_ element: NSObject) -> Bool {
        if element.accessibilityActivate() { return true }
        let point = element.accessibilityActivationPoint
        let under = elements().filter { $0 !== element && $0.accessibilityFrame.contains(point) }
            .sorted { $0.accessibilityFrame.width * $0.accessibilityFrame.height < $1.accessibilityFrame.width * $1.accessibilityFrame.height }
        return under.contains { $0.accessibilityActivate() }
    }

    /// The surface's layout frame, once it has stopped moving (the marker reports it: SpecStyle.swift ParitySurface).
    private static func surface(_ kind: String) async throws -> CGRect {
        var last: String?
        var still = 0
        try await until(seconds: 5, "a \(kind) to open and settle") {
            // Its layout frame (the value) and where it's drawn (its accessibility frame, which a sheet's slide-in
            // moves while the layout frame is already final), both still.
            let marker = topmostMarker(of: kind, in: hostedElements())?.element
            let reading = marker.map { "\($0.accessibilityValue ?? "")|\($0.accessibilityFrame.integral)" }
            still = reading != nil && reading == last ? still + 1 : 0
            last = reading
            return still >= 2
        }
        let parts = (last ?? "").split(separator: "|").first.map { $0.split(separator: ",").compactMap { Double($0) } } ?? []
        guard parts.count == 4 else { throw Failure("the \(kind) reported no frame") }
        return CGRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
    }

    /// Into view first, as a finger scrolls to what it taps: SwiftUI won't activate a control scrolled out of
    /// sight. The innermost scroll view holding it scrolls, along either axis.
    private static func scrollIntoView(_ element: NSObject) {
        guard let window else { return }
        let frame = element.accessibilityFrame
        guard !window.bounds.insetBy(dx: 8, dy: 60).contains(frame) else { return }
        var scrolls: [UIScrollView] = []
        func find(_ view: UIView) {
            if let scroll = view as? UIScrollView { scrolls.append(scroll) }
            view.subviews.forEach(find)
        }
        find(window)
        // Deepest last: the innermost whose content holds the element.
        guard let scroll = scrolls.last(where: { $0.convert(CGRect(origin: .zero, size: $0.contentSize), to: nil).contains(frame) })
        else { return }
        // Centred as far as the content allows, as the web runner's scrolling (Chrome's) leaves it.
        let target = scroll.convert(frame, from: nil)
        let inset = scroll.adjustedContentInset
        let maxX = max(-inset.left, scroll.contentSize.width + inset.right - scroll.bounds.width)
        let maxY = max(-inset.top, scroll.contentSize.height + inset.bottom - scroll.bounds.height)
        scroll.setContentOffset(CGPoint(x: min(max(target.midX - scroll.bounds.width / 2, -inset.left), maxX),
                                        y: min(max(target.midY - scroll.bounds.height / 2, -inset.top), maxY)), animated: false)
        scroll.layoutIfNeeded()
    }

    // MARK: The accessibility tree

    /// What the surface holds, as surface-recipes.mjs lists it on the web: its headings, buttons, fields and
    /// toggles, each with its accessible name and box within the surface.
    /// Only the surface's own: the elements in the group `.paritySurface` makes of the panel (`parity.panel.<kind>`),
    /// or failing that its hosting view, not the page showing through behind it.
    private static func parts(of surfaceKind: String, in surface: CGRect, texts: inout [String]) async -> [[String: Any]] {
        // SwiftUI leaves what's scrolled out of sight out of the accessibility tree, where the web lists the
        // whole panel: scroll the surface's own scroll view through, a screenful at a time, and place each part
        // where it sits in the content, as the web's boxes are.
        // A page lists what's on screen, as the web's viewport does; a panel, all it holds.
        let scroll = surfaceKind == "page" ? nil : scrollView(of: surfaceKind, in: surface)
        let top = scroll.map { -$0.adjustedContentInset.top } ?? 0
        let bottom = scroll.map { max(top, $0.contentSize.height + $0.adjustedContentInset.bottom - $0.bounds.height) } ?? 0
        let start = scroll?.contentOffset ?? .zero
        await untilSteady { visibleParts(of: surfaceKind, in: surface).count }
        var found: [[String: Any]] = []
        var seen = Set<String>()
        var offset = top
        while true {
            if let scroll {
                scroll.setContentOffset(CGPoint(x: start.x, y: offset), animated: false)
                try? await Task.sleep(for: .milliseconds(120))
            }
            let scrolled = scroll.map { $0.contentOffset.y - top } ?? 0
            // Only what's in the scroll view moved; a header or footer around it stays where it was.
            // On subsequent scroll offsets, skip anything outside the scroll view's bounds: headers/footers
            // were already captured at `top`, and scrolled-past children can still report frames overlapping them.
            let scrolling = scroll.map { $0.convert($0.bounds, to: nil).offsetBy(dx: -surface.minX, dy: -surface.minY) }
            // And what it says, the whole way down.
            for text in visibleTexts(of: surfaceKind, in: surface) where !texts.contains(text) { texts.append(text) }
            for part in visibleParts(of: surfaceKind, in: surface) {
                var part = part
                let x = part["x"] as? CGFloat ?? 0
                let rawY = part["y"] as? CGFloat ?? 0
                let centre = CGPoint(x: x + (part["width"] as? CGFloat ?? 0) / 2,
                                     y: rawY + (part["height"] as? CGFloat ?? 0) / 2)
                let inScroll = scrolling?.contains(centre) == true
                if offset > top && !inScroll { continue }
                let y = rawY + (inScroll ? scrolled : 0)
                part["y"] = y
                let key = "\(part["kind"] ?? "")|\(part["name"] ?? "")|\(Int((x / 4).rounded()))|\(Int((y / 4).rounded()))"
                if seen.insert(key).inserted { found.append(part) }
            }
            guard let scroll, offset < bottom else { break }
            offset = min(bottom, offset + scroll.bounds.height * 0.7)
        }
        scroll?.setContentOffset(start, animated: false)
        return found.sorted { ($0["y"] as? CGFloat ?? 0, $0["x"] as? CGFloat ?? 0) < ($1["y"] as? CGFloat ?? 0, $1["x"] as? CGFloat ?? 0) }
    }

    /// Ends editing, and waits for the keyboard to go when there was one.
    private static func endEditing() async {
        guard window?.endEditing(true) == true else { return }
        try? await Task.sleep(for: .milliseconds(400))
    }

    /// The tallest vertical scroll view inside the surface's own hosting view whose content runs past it, if any.
    private static func scrollView(of surfaceKind: String, in surface: CGRect) -> UIScrollView? {
        let host = topmostMarker(of: surfaceKind, in: hostedElements())?.host
        guard let root = host ?? window else { return nil }
        var found: [UIScrollView] = []
        func walk(_ view: UIView) {
            if let scroll = view as? UIScrollView, !scroll.isHidden, scroll.contentSize.height > scroll.bounds.height + 1,
               surface.insetBy(dx: -1, dy: -1).contains(scroll.convert(scroll.bounds, to: nil)) {
                found.append(scroll)
            }
            view.subviews.forEach(walk)
        }
        walk(root)
        return found.max { $0.bounds.height < $1.bounds.height }
    }

    /// The surface's parts on screen now.
    private static func visibleParts(of surfaceKind: String, in surface: CGRect) -> [[String: Any]] {
        let all = hostedElements()
        // The recipe's own surface: a sheet left open beneath a modal has a marker too.
        guard let marker = topmostMarker(of: surfaceKind, in: all) else { return [] }
        let own = marker.panel.map { panel in all.filter { $0.panels.contains { $0 === panel } } } ?? all.filter { $0.host === marker.host }
        return own.map(\.element).compactMap { element in
            let frame = element.accessibilityFrame
            let inSurface = surfaceKind != "page" && marker.panel != nil
                ? (frame.width > 0 && frame.height > 0 && frame.midY >= surface.minY && frame.midY <= surface.maxY)
                : surface.contains(CGPoint(x: frame.midX, y: frame.midY))
            guard inSurface, let kind = kind(of: element),
                  !(identifier(element) ?? "").hasPrefix("parity."), identifier(element) != "ui-test.page" else { return nil }
            var name = element.accessibilityLabel ?? ""
            if name.isEmpty, let field = element as? UITextField { name = field.placeholder ?? "" }
            return ["kind": kind, "name": name, "x": frame.minX - surface.minX, "y": frame.minY - surface.minY,
                    "width": frame.width, "height": frame.height]
        }
    }

    private static func kind(of element: NSObject) -> String? {
        let traits = element.accessibilityTraits
        if traits.contains(.header) { return "heading" }
        if traits.contains(.toggleButton) { return "toggle" }
        if element is UITextField || element is UITextView || traits.contains(.searchField) { return "field" }
        if traits.contains(.button) || traits.contains(.link) { return "button" }
        return nil
    }

    /// SwiftUI builds its accessibility tree only while something is reading it (VoiceOver, a UI-test runner).
    /// Turns on the automation flag a UI-test runner would, as KIF does, so the tree is there to read in-process.
    /// Debug builds only.
    private static func enableAccessibility() {
        guard let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let symbol = dlsym(library, "_AXSSetAutomationEnabled") else { return }
        typealias SetEnabled = @convention(c) (Int32) -> Void
        unsafeBitCast(symbol, to: SetEnabled.self)(1)
    }

    private static var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    }

    /// Every accessibility element in the app's windows, in tree order.
    private static func elements() -> [NSObject] { hostedElements().map(\.element) }

    private typealias Placed = (element: NSObject, host: UIView?, panel: NSObject?, panels: [NSObject])

    /// Every accessibility element in tree order, with the view hosting it (a SwiftUI hosting view: a modal's
    /// is its own).
    /// With the innermost panel group it's in (`parity.panel.<kind>`, SpecStyle.swift ParitySurface), if any, and every
    /// panel around it: a region marked inside another (a plan card in the Days view) is still part of the outer one, as
    /// a nested `data-parity-region` is on the web.
    private static func hostedElements() -> [Placed] {
        var found: [Placed] = []
        var seen = Set<ObjectIdentifier>()
        func walk(_ object: NSObject, _ host: UIView?, _ panels: [NSObject]) {
            guard seen.insert(ObjectIdentifier(object)).inserted else { return }
            if let view = object as? UIView, view.isHidden || view.alpha == 0 { return }
            // The nearest SwiftUI hosting view (_UIHostingView), not a scroll view inside it.
            let host = (object as? UIView).flatMap { String(describing: type(of: $0)).contains("HostingView") ? $0 : nil } ?? host
            let panels = (identifier(object) ?? "").hasPrefix("parity.panel.") ? panels + [object] : panels
            if object.isAccessibilityElement { found.append((object, host, panels.last, panels)) }
            if let children = object.accessibilityElements as? [NSObject] {
                children.forEach { walk($0, host, panels) }
            } else {
                let count = object.accessibilityElementCount()
                if count != NSNotFound {
                    for index in 0..<count { (object.accessibilityElement(at: index) as? NSObject).map { walk($0, host, panels) } }
                }
            }
            if let view = object as? UIView { view.subviews.forEach { walk($0, host, panels) } }
        }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        windows.filter { !$0.isHidden }.forEach { walk($0, nil, []) }
        return found
    }

    /// The `parity.<kind>` marker in the topmost presented view controller (highest presentation depth,
    /// breaking ties by last in tree order). UIWindow's accessibilityElements visits the frontmost modal
    /// before view.subviews visits older covers, so tree-order `.last` would pick an earlier modal behind it.
    private static func topmostMarker(of kind: String, in all: [Placed]) -> Placed? {
        let target = "parity.\(kind)"
        let matches = all.filter { identifier($0.element) == target }
        guard matches.count > 1 else { return matches.first }
        var stack: [UIView] = []
        var vc = window?.rootViewController
        while let current = vc {
            if let view = current.viewIfLoaded { stack.append(view) }
            vc = current.presentedViewController
        }
        func depth(of placed: Placed) -> Int {
            guard let host = placed.host else { return -1 }
            return stack.lastIndex { host.isDescendant(of: $0) } ?? -1
        }
        var best = matches[0]
        var bestDepth = depth(of: best)
        for candidate in matches.dropFirst() {
            let d = depth(of: candidate)
            if d >= bestDepth {
                best = candidate
                bestDepth = d
            }
        }
        return best
    }

    /// SwiftUI's elements answer `accessibilityIdentifier` without declaring UIAccessibilityIdentification.
    private static func identifier(_ object: NSObject) -> String? {
        if let identified = object as? UIAccessibilityIdentification { return identified.accessibilityIdentifier }
        let selector = NSSelectorFromString("accessibilityIdentifier")
        return object.responds(to: selector) ? object.perform(selector)?.takeUnretainedValue() as? String : nil
    }

    /// Waits until `count` reads the same three times running (150ms), for up to three seconds: content still
    /// arriving keeps changing it.
    private static func untilSteady(_ count: () -> Int) async {
        var last = -1
        var same = 0
        let deadline = Date().addingTimeInterval(3)
        while same < 3 && Date() < deadline {
            let now = count()
            same = now == last ? same + 1 : 0
            last = now
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Checks `condition` each frame or so until it holds, or fails after `seconds`.
    private static func until(seconds: Double, _ what: String, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() {
            guard Date() < deadline else { throw Failure("waited \(Int(seconds))s for \(what)") }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    // MARK: Screenshots

    private static func screenshot() -> UIImage? {
        guard let window else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.screen.scale
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    private static func crop(_ image: UIImage, to frame: CGRect) -> UIImage? {
        let scale = image.scale
        let pixels = CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale)
        return image.cgImage?.cropping(to: pixels.integral).map { UIImage(cgImage: $0, scale: scale, orientation: .up) }
    }
}
#endif
