import XCTest
@testable import BeautifulMermaid

final class LayoutTests: XCTestCase {

    func testEdgesThatCrossNestedSubgraphsReachTheirNodes() throws {
        try assertEdgesReachTheirEnds("""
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
    }

    /// An edge between two children of the same subgraph, one of them a subgraph itself, used to be
    /// drawn offset by the position of the subgraph around them (issue #7).
    func testEdgesToANeighbouringSubgraphReachIt() throws {
        let sources = [
            "flowchart TD\nsubgraph T\n  a --> B\n  subgraph B\n    x1 --> x2\n  end\nend",
            "flowchart TD\nsubgraph T\n  subgraph B\n    x1 --> x2\n  end\n  a --> B\nend",
            "flowchart TD\nsubgraph O\n  subgraph T\n    a --> B\n    subgraph B\n      x1 --> x2\n    end\n  end\nend",
            "flowchart TD\nsubgraph T\n  A --> B\n  subgraph A\n    y1 --> y2\n  end\n  subgraph B\n    x1 --> x2\n  end\nend",
            "stateDiagram-v2\nstate T {\n  a --> B\n  state B {\n    x1 --> x2\n  }\n}",
            "stateDiagram-v2\nstate T {\n  state B {\n    x1 --> x2\n  }\n  a --> B\n}",
        ]
        for source in sources { try assertEdgesReachTheirEnds(source) }
    }

    /// Checks that every edge starts and ends on the border of its node or subgraph, and has no diagonal segment.
    private func assertEdgesReachTheirEnds(_ source: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let layout = try Engine.layout(source)
        var boxes: [String: CGRect] = [:]
        for node in try XCTUnwrap(layout.flowchartNodes, file: file, line: line) {
            boxes[node.id] = CGRect(x: node.x, y: node.y, width: node.width, height: node.height)
        }
        var groups = layout.flowchartGroups ?? []
        while let group = groups.popLast() {
            boxes[group.id] = CGRect(x: group.x, y: group.y, width: group.width, height: group.height)
            groups += group.children
        }
        for edge in try XCTUnwrap(layout.flowchartEdges, file: file, line: line) {
            let name = "\(edge.source) --> \(edge.target) in \(source.debugDescription)"
            for (id, point) in [(edge.source, edge.points.first), (edge.target, edge.points.last)] {
                let box = try XCTUnwrap(boxes[id], name, file: file, line: line)
                let point = try XCTUnwrap(point, name, file: file, line: line)
                let outer = box.insetBy(dx: -1, dy: -1), inner = box.insetBy(dx: 1, dy: 1)
                let touches = outer.contains(CGPoint(x: point.x, y: point.y)) && !inner.contains(CGPoint(x: point.x, y: point.y))
                XCTAssertTrue(touches, "\(name) does not touch \(id): \(point) vs \(box)", file: file, line: line)
            }
            for (from, to) in zip(edge.points, edge.points.dropFirst()) {
                XCTAssertTrue(abs(from.x - to.x) < 0.5 || abs(from.y - to.y) < 0.5, "\(name) has a diagonal segment", file: file, line: line)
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
