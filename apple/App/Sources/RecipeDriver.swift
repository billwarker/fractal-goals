#if DEBUG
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
        if model.phase == .signedOut { try await model.signIn(identifier: "sweep_admin", password: "SweepAdmin123!") }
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
            do {
                // A saved session another server's database doesn't know signs the app out once it syncs.
                if model.phase != .ready { try await signedIn(model) }
                try await open("/sweep-showcase-root/\(recipe.open)", theme: theme)
                if dump { try describe(elements()).write(to: folder.appending(path: "\(recipe.id).before.txt"), atomically: true, encoding: .utf8) }
                for step in recipe.steps { try await tap(step.tap) }
                let frame = try await surface(recipe.surface)
                let screen = window?.bounds ?? .zero
                let contents = await parts(of: recipe.surface, in: frame)
                results[recipe.id] = ["x": frame.minX, "y": frame.minY, "width": frame.width, "height": frame.height,
                                      "screenWidth": screen.width, "screenHeight": screen.height, "parts": contents]
                if let image = screenshot() {
                    try image.pngData()?.write(to: folder.appending(path: "\(recipe.id).screen.png"))
                    try crop(image, to: frame)?.pngData()?.write(to: folder.appending(path: "\(recipe.id).png"))
                }
            } catch {
                results[recipe.id] = ["error": "\(error)"]
                if dump { try? describe(elements()).write(to: folder.appending(path: "\(recipe.id).failed.txt"), atomically: true, encoding: .utf8) }
            }
        }
        let data = try JSONSerialization.data(withJSONObject: results, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: resultsFile)
    }

    // MARK: Steps

    /// Back to a page, with whatever the last recipe opened closed, once its screens are built.
    private static func open(_ path: String, theme: String) async throws {
        var link = URLComponents(string: "fractalgoals://ui-test/open")!
        link.queryItems = [URLQueryItem(name: "path", value: path), URLQueryItem(name: "theme", value: theme)]
        let generation = "\(UITestControl.shared.generation + 1)"
        UITestControl.shared.handle(link.url!)
        do {
            try await until(seconds: 15, "the page \(path)") {
                let all = elements()
                return all.contains { identifier($0) == "ui-test.page" && $0.accessibilityValue == generation }
                    && all.contains { $0.accessibilityLabel == "Switch fractal" }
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
    private static func tap(_ tap: Recipe.Step.Tap) async throws {
        let match: (NSObject) -> Bool
        if let name = tap.button {
            match = { $0.accessibilityTraits.contains(.button) && ($0.accessibilityLabel ?? "").hasPrefix(name) }
        } else if let name = tap.text {
            // A row's texts read as one element here ("Activity, Create a reusable…"), where XCUITest also
            // sees each text: any of its parts may start with the name.
            match = { ($0.accessibilityLabel ?? "").components(separatedBy: ", ").contains { $0.hasPrefix(name) } }
        } else if tap.day == "today" {
            let formatter = DateFormatter()
            formatter.dateFormat = "EEEE, MMMM d"
            let today = formatter.string(from: Date())
            match = { ($0.accessibilityLabel ?? "").hasPrefix(today) }
        } else {
            throw Failure("unknown step")
        }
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
            let marker = elements().last { identifier($0) == "parity.\(kind)" }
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
    private static func parts(of surfaceKind: String, in surface: CGRect) async -> [[String: Any]] {
        // SwiftUI leaves what's scrolled out of sight out of the accessibility tree, where the web lists the
        // whole panel: scroll the surface's own scroll view through, a screenful at a time, and place each part
        // where it sits in the content, as the web's boxes are.
        let scroll = scrollView(in: surface)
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

    /// The tallest vertical scroll view inside the surface whose content runs past it, if any.
    private static func scrollView(in surface: CGRect) -> UIScrollView? {
        guard let window else { return nil }
        var found: [UIScrollView] = []
        func walk(_ view: UIView) {
            if let scroll = view as? UIScrollView, !scroll.isHidden, scroll.contentSize.height > scroll.bounds.height + 1,
               surface.insetBy(dx: -1, dy: -1).contains(scroll.convert(scroll.bounds, to: nil)) {
                found.append(scroll)
            }
            view.subviews.forEach(walk)
        }
        walk(window)
        return found.max { $0.bounds.height < $1.bounds.height }
    }

    /// The surface's parts on screen now.
    private static func visibleParts(of surfaceKind: String, in surface: CGRect) -> [[String: Any]] {
        let all = hostedElements()
        // The recipe's own surface: a sheet left open beneath a modal has a marker too.
        guard let marker = all.last(where: { identifier($0.element) == "parity.\(surfaceKind)" }) else { return [] }
        let own = marker.panel.map { panel in all.filter { $0.panel === panel } } ?? all.filter { $0.host === marker.host }
        return own.map(\.element).compactMap { element in
            let frame = element.accessibilityFrame
            guard surface.contains(CGPoint(x: frame.midX, y: frame.midY)), let kind = kind(of: element),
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

    private typealias Placed = (element: NSObject, host: UIView?, panel: NSObject?)

    /// Every accessibility element in tree order, with the view hosting it (a SwiftUI hosting view: a modal's
    /// is its own).
    /// With the innermost panel group it's in (`parity.panel.<kind>`, SpecStyle.swift ParitySurface), if any.
    private static func hostedElements() -> [Placed] {
        var found: [Placed] = []
        var seen = Set<ObjectIdentifier>()
        func walk(_ object: NSObject, _ host: UIView?, _ panel: NSObject?) {
            guard seen.insert(ObjectIdentifier(object)).inserted else { return }
            if let view = object as? UIView, view.isHidden || view.alpha == 0 { return }
            // The nearest SwiftUI hosting view (_UIHostingView), not a scroll view inside it.
            let host = (object as? UIView).flatMap { String(describing: type(of: $0)).contains("HostingView") ? $0 : nil } ?? host
            let panel = (identifier(object) ?? "").hasPrefix("parity.panel.") ? object : panel
            if object.isAccessibilityElement { found.append((object, host, panel)) }
            if let children = object.accessibilityElements as? [NSObject] {
                children.forEach { walk($0, host, panel) }
            } else {
                let count = object.accessibilityElementCount()
                if count != NSNotFound {
                    for index in 0..<count { (object.accessibilityElement(at: index) as? NSObject).map { walk($0, host, panel) } }
                }
            }
            if let view = object as? UIView { view.subviews.forEach { walk($0, host, panel) } }
        }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        windows.filter { !$0.isHidden }.forEach { walk($0, nil, nil) }
        return found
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
