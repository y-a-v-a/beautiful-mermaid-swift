import XCTest
@testable import BeautifulMermaid

final class FlowchartParsingTests: XCTestCase {

    // MARK: - Statements

    func testEdgesWithoutSpaces() throws {
        XCTAssertEqual(try Engine.edges("graph TD; A-->B; B-->C;"), ["A>B", "B>C"])
        XCTAssertEqual(try Engine.edges("graph TD\nA---B\nB-.->C\nC==>D"), ["A>B", "B>C", "C>D"])
    }

    func testEdgeLabels() throws {
        XCTAssertEqual(try Engine.edges("graph TD\nA -->|yes| B"), ["A>B:yes"])
        XCTAssertEqual(try Engine.edges("graph TD\nA --> |yes| B"), ["A>B:yes"])
        XCTAssertEqual(try Engine.edges("graph TD\nA -- yes --> B"), ["A>B:yes"])
        XCTAssertEqual(try Engine.edges("graph TD\nA--yes-->B"), ["A>B:yes"])
    }

    func testLongLinksAndCrossOrCircleEnds() throws {
        XCTAssertEqual(try Engine.edges("graph TD\nA ----> B\nB --x C\nC --o D"), ["A>B", "B>C", "C>D"])
    }

    func testNodeIdsWithDotsAndHyphens() throws {
        XCTAssertEqual(try Engine.edges("graph TD\na.b --> c-d"), ["a.b>c-d"])
    }

    func testSemicolonsAndBracketsInsideQuotedLabels() throws {
        XCTAssertEqual(try Engine.labels(#"graph TD; A["one; two"] --> B["arr[0] x"]"#), ["A": "one; two", "B": "arr[0] x"])
    }

    func testCommentsAreDroppedBeforeSplitting() throws {
        XCTAssertEqual(try Engine.edges("%% title\ngraph TD\nA --> B\n%% todo; X --> Y"), ["A>B"])
    }

    func testEntitiesAreDecodedOnce() throws {
        XCTAssertEqual(try Engine.labels("graph TD\nA[a &lt; b] --> B[&amp;lt;]"), ["A": "a < b", "B": "&lt;"])
    }

    // MARK: - Header

    func testHeaderWithoutDirection() throws {
        let graph: original_src_types.MermaidGraph = try Engine.payload("graph\nA --> B")
        XCTAssertEqual(graph.direction, .TD)
    }

    func testInvalidSourceThrows() {
        XCTAssertThrowsError(try MermaidParser.parse("")) { error in
            XCTAssertEqual(error as? FlowchartParserError, .emptyDiagram)
        }
        XCTAssertThrowsError(try MermaidParser.parse("%% only a comment")) { error in
            XCTAssertEqual(error as? FlowchartParserError, .emptyDiagram)
        }
        XCTAssertThrowsError(try MermaidParser.parse("hello world")) { error in
            XCTAssertEqual(error as? FlowchartParserError, .invalidHeader("hello world"))
        }
    }

    // MARK: - Definitions after first use

    func testLabelsDefinedAfterFirstUse() throws {
        XCTAssertEqual(try Engine.labels("graph TD\nA --> B\nB[Nice label]")["B"], "Nice label")
        XCTAssertEqual(try Engine.labels("stateDiagram-v2\ns1 --> s2\ns1 : Idle state")["s1"], "Idle state")
    }

    // MARK: - Styles

    func testColorFunctionsInStyles() throws {
        let layout = try Engine.layout("""
        graph TD
          A --> B
          style A fill:rgb(255, 0, 0),stroke:#00f
          classDef soft fill:rgba(0,0,255,0.5),color:#fff
          class B soft
          linkStyle 0 stroke:rgb(1, 2, 3),stroke-width:3px
        """)
        let nodes = try XCTUnwrap(layout.flowchartNodes)
        XCTAssertEqual(nodes.first { $0.id == "A" }?.inlineStyle, ["fill": "rgb(255, 0, 0)", "stroke": "#00f"])
        XCTAssertEqual(nodes.first { $0.id == "B" }?.inlineStyle, ["fill": "rgba(0,0,255,0.5)", "color": "#fff"])
        XCTAssertEqual(layout.flowchartEdges?.first?.inlineStyle, ["stroke": "rgb(1, 2, 3)", "stroke-width": "3px"])
    }

    // MARK: - Subgraphs

    private func subgraphs(_ source: String) throws -> [original_src_types.MermaidSubgraph] {
        try Engine.payload(source, as: original_src_types.MermaidGraph.self).subgraphs
    }

    func testSubgraphsWithTheSameName() throws {
        let source = """
        graph TD
          subgraph Team
            A --> B
          end
          subgraph Team
            C --> D
          end
        """
        let groups = try subgraphs(source)
        XCTAssertEqual(groups.map(\.label), ["Team", "Team"])
        XCTAssertEqual(Set(groups.map(\.id)).count, 2)
        XCTAssertEqual(try Engine.layout(source).flowchartGroups?.count, 2)
    }

    func testNodeMentionedInSubgraphAfterFirstUseJoinsIt() throws {
        XCTAssertEqual(try subgraphs("graph TD\nA --> B\nsubgraph S\nA\nend").first?.nodeIds, ["A"])
    }

    func testUnclosedSubgraphIsKept() throws {
        XCTAssertEqual(try subgraphs("graph TD\nsubgraph S\nA --> B").first?.nodeIds, ["A", "B"])
    }

    // MARK: - Composite states

    func testCompositeStateOpenedTwiceIsMerged() throws {
        let groups = try subgraphs("""
        stateDiagram-v2
          state Work {
            a --> b
          }
          state Work {
            b --> c
          }
        """)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first.map { Set($0.nodeIds) }, ["a", "b", "c"])
    }
}
