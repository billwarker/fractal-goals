import Foundation
import SwiftUI
import Testing
@testable import FractalDesign

/// ComponentSpecs.swift against the web's measured specs (tests/fixtures/component_specs.json) and the
/// design tokens: a spec naming a token must still have that token's colour, or the specs are stale.
@Suite("Component specs measured from the web")
struct ComponentSpecsTests {
    static var specimens: [String: [String: Any]] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try! Data(contentsOf: root.appending(path: "tests/fixtures/component_specs.json"))
        return (try! JSONSerialization.jsonObject(with: data) as! [String: Any])["specimens"] as! [String: [String: Any]]
    }

    @Test func everySpecimenIsGeneratedFromTheFixture() {
        let specimens = Self.specimens
        #expect(Set(ComponentSpecs.all.keys) == Set(specimens.keys))
        for (id, entry) in specimens {
            let spec = ComponentSpecs.all[id]
            #expect(spec?.specHash == entry["specHash"] as? String, "\(id) is stale: run generate-component-specs.mjs")
            #expect(spec?.component == entry["component"] as? String, "\(id)")
            let root = entry["root"] as! [String: Any]
            #expect(spec?.root.height == (root["height"] as! NSNumber).doubleValue, "\(id)")
            #expect(spec?.root.radius == (root["radius"] as! NSNumber).doubleValue, "\(id)")
        }
    }

    @Test func namedColoursMatchTheirTokensInBothThemes() {
        let tokens = DesignTokens.shared.colors
        for spec in ComponentSpecs.all.values {
            for box in [spec.root] + Array(spec.parts.values) {
                for color in [box.background, box.foreground, box.border].compactMap({ $0 }) {
                    guard let token = color.token, token != "clear" else { continue }
                    #expect(tokens.light[token] == String(format: "#%08x", color.light), "\(spec.id) \(token) light")
                    #expect(tokens.dark[token] == String(format: "#%08x", color.dark), "\(spec.id) \(token) dark")
                }
            }
        }
    }

    @Test func specsReadAsTheWebRendersThem() {
        let button = ComponentSpecs.buttonSecondarySm.root
        // Touch screens: the web's small button grows to a 44pt target.
        #expect(button.minHeight == 44 && button.height == 44)
        #expect(button.background.isClear && button.border?.token == "color-border")
        #expect(button.weight == .medium)
        #expect(ComponentSpecs.buttonPrimaryMd.root.background.token == "color-brand-primary")
        #expect(ComponentSpecs.inputDefault[part: "field"]?.padding == EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        #expect(SpecColor.clear.isClear)
    }
}
