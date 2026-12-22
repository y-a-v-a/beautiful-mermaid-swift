import XCTest
@testable import BeautifulMermaid

final class LayoutTests: XCTestCase {

    func testEdgesThatCrossNestedSubgraphsReachTheirNodes() throws {
        let layout = try Engine.layout("""
        graph TD
          subgraph O [Outer]
            direction LR
            subgraph I [Inner]
              a --> b
            end
            c --> a
          end
          d --> a
          b --> e
        """)
        let nodes = try XCTUnwrap(layout.flowchartNodes)
        for edge in try XCTUnwrap(layout.flowchartEdges) {
            let name = "\(edge.source) --> \(edge.target)"
            for (id, point) in [(edge.source, edge.points.first), (edge.target, edge.points.last)] {
                let node = try XCTUnwrap(nodes.first { $0.id == id })
                let border = CGRect(x: node.x, y: node.y, width: node.width, height: node.height).insetBy(dx: -1, dy: -1)
                let point = try XCTUnwrap(point, name)
                XCTAssertTrue(border.contains(CGPoint(x: point.x, y: point.y)), "\(name) does not touch \(id)")
            }
            for (from, to) in zip(edge.points, edge.points.dropFirst()) {
                XCTAssertTrue(abs(from.x - to.x) < 0.5 || abs(from.y - to.y) < 0.5, "\(name) has a diagonal segment")
            }
        }
    }

    /// A diagram that is too large for ELK's time limit used to be drawn without its subgraphs.
    func testEngineErrorsReachTheCaller() throws {
        struct EngineError: Error {}
        for source in ["graph TD\nsubgraph S\nA --> B\nend", "graph TD\nsubgraph S\ndirection LR\nA --> B\nend"] {
            let graph = try MermaidParser.parse(source)
            var calls = 0
            XCTAssertThrowsError(try layoutGraphSync(graph, config: LayoutConfig()) { elkGraph in
                calls += 1
                // Only the first layout fails, so that a second attempt would hide the error.
                if calls == 1 { throw EngineError() }
                return elkGraph
            }, source) { XCTAssertTrue($0 is EngineError, "\($0)") }
            XCTAssertEqual(calls, 1, source)
        }
    }

    /// Dictionary order differs between processes but also between instances, so a few runs are enough
    /// to notice output that depends on it.
    func testOutputIsTheSameEveryTime() throws {
        let sources = [
            "graph TD\nA --> B\nB --> C\nC --> D\nlinkStyle 0 stroke:#f00\nlinkStyle 1 stroke:#0f0\nlinkStyle 2 stroke:#00f",
            "xychart-beta\nx-axis [a, b, c]\nline [1, 2, 3]\nline [3, 2, 1]",
            "classDiagram\nC --> M : updates\nC --> V : refreshes\nV --> M : reads\nM ..> V : notifies",
        ]
        for source in sources {
            XCTAssertEqual(Set(try (0..<8).map { _ in try renderMermaidSVG(source) }).count, 1, source)
            XCTAssertEqual(Set(try (0..<8).map { _ in try Engine.ascii(source) }).count, 1, source)
        }
    }
}

final class ASCIIFlowchartTests: XCTestCase {

    func testDeepDiagram() throws {
        let source = "graph TD\n" + (1..<40).map { "n\($0) --> n\($0 + 1)" }.joined(separator: "\n")
        XCTAssertTrue(try Engine.ascii(source).contains("n40"))
    }

    func testCycleThroughSubgraphs() throws {
        let ascii = try Engine.ascii("""
        graph TD
          subgraph One
            A --> B
          end
          subgraph Two
            C --> A
          end
          B --> C
        """)
        for text in ["One", "Two", "A", "B", "C"] {
            XCTAssertTrue(ascii.contains(text), "\(text) is missing in\n\(ascii)")
        }
    }

    func testEntitiesAreDecoded() throws {
        XCTAssertTrue(try Engine.ascii("graph TD\nA[Fix &amp; Retry] --> B").contains("Fix & Retry"))
    }
}
