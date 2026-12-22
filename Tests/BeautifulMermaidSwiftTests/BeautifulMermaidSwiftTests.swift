import XCTest
@testable import BeautifulMermaid

final class BeautifulMermaidSwiftTests: XCTestCase {
    /// The version in the code was still 0.1.1 when 1.0 was released.
    func testVersionIsTheNewestOneInTheChangelog() throws {
        let changelog = ExporterPaths.repository.appendingPathComponent("CHANGELOG.md")
        let lines = try String(contentsOf: changelog, encoding: .utf8).components(separatedBy: "\n")
        XCTAssertEqual(lines.first { $0.hasPrefix("## ") }, "## \(MermaidRenderer.version)")
    }

    func testFlowSvgContainsNodes() throws {
        let svg = try renderMermaidSVG(
            """
            graph TD
              A[Start] --> B[End]
            """,
            RenderOptions()
        )
        XCTAssertTrue(svg.contains("class=\"node\""), "Expected flow SVG to include rendered nodes")
    }

    func testRenderImageForSimpleFlowIsNonNil() throws {
        let image = try MermaidRenderer.renderImage(
            source: """
            graph TD
              A[Start] --> B[End]
            """
        )
        XCTAssertNotNil(image, "Expected MermaidRenderer.renderImage to return a rasterizable image")
    }

    /// Reproduces crash in flow-15 (subgraph with direction override).
    func testFlow15SubgraphDirectionCrash() throws {
        let source = """
        graph TD
          subgraph pipeline [Processing Pipeline]
            direction LR
            A[Input] --> B[Parse] --> C[Transform] --> D[Output]
          end
          E[Source] --> A
          D --> F[Sink]
        """
        let svg = try renderMermaidSVG(source, RenderOptions())
        XCTAssertFalse(svg.isEmpty)
    }

    /// Reproduces LongEdgeJoiner crash on state-2-composite.
    func testState2CompositeCrash() throws {
        let source = """
        stateDiagram-v2
          [*] --> Idle
          Idle --> Processing : submit
          state Processing {
            parse --> validate
            validate --> execute
          }
          Processing --> Complete : done
          Processing --> Error : fail
          Error --> Idle : retry
          Complete --> [*]
        """
        let svg = try renderMermaidSVG(source, RenderOptions())
        XCTAssertFalse(svg.isEmpty)
    }

    func testFlow6EdgeStyles() throws {
        let source = "graph TD\n  A[Source] -->|solid| B[Target 1]\n  A -.->|dotted| C[Target 2]\n  A ==>|thick| D[Target 3]"
        let svg = try renderMermaidSVG(source, RenderOptions())
        XCTAssertFalse(svg.isEmpty)
    }

    func testFlow8BidirectionalEdgeLabels() throws {
        let source = "graph LR\n  A[Client] <-->|sync| B[Server]\n  B <-.->|heartbeat| C[Monitor]\n  C <==>|data| D[Storage]"
        let svg = try renderMermaidSVG(source, RenderOptions())
        XCTAssertFalse(svg.isEmpty)
    }

    func testSimpleTDNodeOrder() throws {
        let source = "graph TD\n  A[Start] --> B[End]"
        let pos = try MermaidRenderer.layout(source)
        let nodes = pos.flowchartNodes!
        let nodeA = nodes.first { $0.id == "A" }!
        let nodeB = nodes.first { $0.id == "B" }!
        XCTAssertLessThan(nodeA.y, nodeB.y, "In graph TD, source A should be above target B (lower y)")
    }

    func testSimpleBTNodeOrder() throws {
        let source = "graph BT\n  A[Foundation] --> B[Layer 2] --> C[Top]"
        let pos = try MermaidRenderer.layout(source)
        let nodes = pos.flowchartNodes!
        let nodeA = nodes.first { $0.id == "A" }!
        let nodeC = nodes.first { $0.id == "C" }!
        XCTAssertGreaterThan(nodeA.y, nodeC.y, "In graph BT, source A should be below target C (higher y)")
    }

    func testFlow14NestedSubgraphs() throws {
        let source = """
        graph TD
          subgraph Cloud
            subgraph us-east [US East Region]
              A[Web Server] --> B[App Server]
            end
            subgraph us-west [US West Region]
              C[Web Server] --> D[App Server]
            end
          end
          E[Load Balancer] --> A
          E --> C
        """
        let pos = try MermaidRenderer.layout(source)
        let cloud = try XCTUnwrap(pos.flowchartGroups?.first)
        XCTAssertEqual(cloud.children.map(\.label), ["US East Region", "US West Region"])

        func rect(_ group: PositionedGroup) -> CGRect {
            CGRect(x: group.x, y: group.y, width: group.width, height: group.height)
        }
        for region in cloud.children {
            XCTAssertTrue(rect(cloud).contains(rect(region)), "\(region.label) sticks out of its parent")
        }
        XCTAssertFalse(rect(cloud.children[0]).intersects(rect(cloud.children[1])))
    }

    /// The targets are in the order in which the edges are written, in both directions.
    func testFlow6TargetOrder() throws {
        for direction in ["TD", "LR"] {
            let pos = try MermaidRenderer.layout("graph \(direction)\n  A[Source] -->|solid| B[Target 1]\n  A -.->|dotted| C[Target 2]\n  A ==>|thick| D[Target 3]")
            let nodes = try XCTUnwrap(pos.flowchartNodes).filter { $0.id != "A" }
            let sorted = nodes.sorted { direction == "TD" ? $0.x < $1.x : $0.y < $1.y }
            XCTAssertEqual(sorted.map(\.id), ["B", "C", "D"], direction)
            XCTAssertTrue(try XCTUnwrap(pos.flowchartEdges).allSatisfy { $0.labelPosition != nil }, direction)
        }
    }
}
