import XCTest
@testable import BeautifulMermaid

/// Helpers for tests of parsing, layout, SVG and ASCII. They need neither UIKit nor AppKit.
enum Engine {
    static func layout(_ source: String) throws -> PositionedGraph {
        try GraphLayout().layout(MermaidParser.parse(source))
    }

    static func ascii(_ source: String) throws -> String {
        try original_src_ascii_index.renderMermaidASCII(source, options: .init())
    }

    static func payload<Payload>(_ source: String, as type: Payload.Type = Payload.self) throws -> Payload {
        // Outside `XCTUnwrap`, which would report an expected error as a failure.
        let graph = try MermaidParser.parse(source)
        return try XCTUnwrap(graph.payload as? Payload)
    }

    /// The edges of a flowchart or state diagram, as `source>target` or `source>target:label`.
    static func edges(_ source: String) throws -> [String] {
        try XCTUnwrap(layout(source).flowchartEdges).map { edge in
            "\(edge.source)>\(edge.target)" + (edge.label.map { ":\($0)" } ?? "")
        }
    }

    /// The labels of the nodes of a flowchart or state diagram, by id.
    static func labels(_ source: String) throws -> [String: String] {
        let nodes = try XCTUnwrap(layout(source).flowchartNodes)
        return Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0.label) })
    }
}
