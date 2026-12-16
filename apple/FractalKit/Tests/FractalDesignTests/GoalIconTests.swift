import Foundation
import SwiftUI
import Testing
@testable import FractalDesign

@Suite("Goal icons and the web's geometry")
struct GoalIconTests {
    @Test func pathsParseAsTheWebWritesThem() {
        let triangle = SVGPath.parse("M50 5 L95 85 L5 85 Z")
        #expect(triangle.boundingRect == CGRect(x: 5, y: 5, width: 90, height: 80))
        // illusionGeometry.js draws circles as two relative half arcs.
        let circle = SVGPath.parse("M40 50 a10 10 0 1 0 20 0 a10 10 0 1 0 -20 0 Z")
        let bounds = circle.boundingRect
        #expect(abs(bounds.minX - 40) < 0.01 && abs(bounds.maxX - 60) < 0.01)
        #expect(abs(bounds.minY - 40) < 0.01 && abs(bounds.maxY - 60) < 0.01)
        #expect(abs(SVGPath.length(of: circle) - 2 * .pi * 10) < 0.1)
        #expect(SVGPath.parse("M0 0 h10 v10 H0 z").boundingRect == CGRect(x: 0, y: 0, width: 10, height: 10))
        #expect(SVGPath.parse("M1e1-5 L2.5.5").boundingRect.minX == 2.5)
    }

    @Test func everyImpossibleFigureLoads() {
        #expect(Set(GoalIllusions.shared.names) == ["cube-star", "impossible-cube", "impossible-ring", "penrose-tribar"])
    }

    /// Writes every icon, plain and SMART, to FRACTAL_ICON_SHEET for a look beside the web's.
    @MainActor
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FRACTAL_ICON_SHEET"] != nil))
    func iconSheet() throws {
        let shapes = ["circle", "square", "triangle", "diamond", "hexagon", "star", "twelve-point-star", "check"]
            + GoalIllusions.shared.names
        let sheet = VStack(spacing: 8) {
            ForEach([false, true], id: \.self) { smart in
                HStack(spacing: 8) {
                    ForEach(shapes, id: \.self) { shape in
                        GoalIcon(shape: shape, color: Color(red: 0.31, green: 0.61, blue: 0.98),
                                 secondaryColor: Color(red: 0.11, green: 0.14, blue: 0.18), isSmart: smart, size: 64)
                    }
                }
            }
        }
        .padding(8)
        .background(Color(red: 0.07, green: 0.08, blue: 0.1))
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FRACTAL_ICON_SHEET"]!)
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }
}

@Suite("Theme colours shared with the web")
struct ThemeColorTests {
    @Test func everySharedCaseAdaptsAsTheWebDoes() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "tests/fixtures/theme_color_cases.json"))
        let cases = (try JSONSerialization.jsonObject(with: data) as! [String: Any])["cases"] as! [[String: Any]]
        #expect(cases.count == 64)
        for entry in cases {
            let hex = entry["hex"] as! String, theme = entry["theme"] as! String
            let minimum = (entry["min_contrast"] as! NSNumber).doubleValue
            #expect(ThemeColors.adapt(hex, dark: theme == "dark", minContrast: minimum) == entry["expected"] as? String,
                    "\(hex) \(theme) \(minimum)")
        }
    }

    @Test func brightnessAndTextColourMatchTheWeb() {
        #expect(ThemeColors.adjustBrightness("#4f9cf9", -0.6) == "#203e64")
        #expect(ThemeColors.textColor(on: "#ffeb3b") == "#1a1a1a")
        #expect(ThemeColors.textColor(on: "#102235") == "#FFFFFF")
    }

    /// illusionShapes.js animates the cube star's faces by path keyframes; SVG blends them, so the app must too
    /// (stepping from frame to frame made it judder).
    @Test func pathKeyframesBlendAsSVGDoes() throws {
        let json = #"{"attr": "d", "values": ["M10 0 L20 0 Z", "M30 10 L40 10 Z", "M50 20 L60 20 Z"], "dur": 2}"#
        let anim = try JSONDecoder().decode(GoalIllusions.Illusion.Animation.self, from: Data(json.utf8))
        // A quarter of the way: halfway between the first two keyframes.
        let quarter = try #require(anim.interpolatedPath(for: 0.25))
        let (_, numbers) = GoalIllusions.Illusion.Animation.split(quarter)
        #expect(numbers == [20, 5, 30, 5])
        // Keyframes that don't share their commands step instead.
        let mixed = #"{"attr": "d", "values": ["M0 0 L1 1 Z", "M0 0 Q1 1 2 2 Z"], "dur": 1}"#
        let stepping = try JSONDecoder().decode(GoalIllusions.Illusion.Animation.self, from: Data(mixed.utf8))
        #expect(stepping.interpolatedPath(for: 0.5) == nil)
    }
}
