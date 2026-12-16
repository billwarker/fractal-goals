import Foundation
import Testing
@testable import FractalUI

@Suite("The embedded web app's host")
struct WebHostTests {
    @Test func filesAreServedAndRoutesGetTheApp() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appending(path: "assets"), withIntermediateDirectories: true)
        try Data("<!doctype html>".utf8).write(to: root.appending(path: "index.html"))
        try Data("x".utf8).write(to: root.appending(path: "assets/app.js"))
        #expect(AppSchemeHandler.file(for: "/assets/app.js", in: root).lastPathComponent == "app.js")
        #expect(AppSchemeHandler.file(for: "/r/goals", in: root).lastPathComponent == "index.html")
        #expect(AppSchemeHandler.file(for: "/", in: root).lastPathComponent == "index.html")
        // Never a file outside the bundle.
        #expect(AppSchemeHandler.file(for: "/../../etc/hosts", in: root).lastPathComponent == "index.html")
    }

    @Test func onlyTheAppAndItsEmbedsLoadInside() {
        #expect(WebNavigation.mayLoad(URL(string: "app://localhost/r/goals")!))
        #expect(WebNavigation.mayLoad(URL(string: "https://www.youtube-nocookie.com/embed/x")!))
        #expect(!WebNavigation.mayLoad(URL(string: "https://my.fractalgoals.com/")!))
        #expect(!WebNavigation.mayLoad(URL(string: "https://www.youtube.com.evil.test/")!))
        #expect(!WebNavigation.mayLoad(URL(string: "app://elsewhere/")!))
    }
}
