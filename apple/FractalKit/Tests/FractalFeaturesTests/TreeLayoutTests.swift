import Foundation
import Testing
@testable import FractalFeatures

@Suite("Goals tree mode's layout, as the web's dagre layout places it")
struct TreeLayoutTests {
    struct Case: Decodable {
        let name: String
        let compact: Bool
        let nodes: [String]
        let edges: [[String]]
        let positions: [String: [Double]]
    }

    struct File: Decodable { let cases: [Case] }

    static let cases: [Case] = {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../..").standardized
        let data = try! Data(contentsOf: root.appending(path: "tests/fixtures/flow_tree_layout_cases.json"))
        return try! JSONDecoder().decode(File.self, from: data).cases
    }()

    @Test(arguments: TreeLayoutTests.cases.map(\.name))
    func placesNodesWhereTheWebDoes(_ name: String) throws {
        let fixture = try #require(Self.cases.first { $0.name == name })
        let positions = TreeLayout.positions(nodes: fixture.nodes, edges: fixture.edges.map { ($0[0], $0[1]) },
                                             dimensions: fixture.compact ? .compact : .regular)
        for (id, expected) in fixture.positions {
            let point = try #require(positions[id])
            #expect(abs(point.x - expected[0]) < 0.001 && abs(point.y - expected[1]) < 0.001,
                    "\(id): \(point) is not \(expected)")
        }
    }
}
