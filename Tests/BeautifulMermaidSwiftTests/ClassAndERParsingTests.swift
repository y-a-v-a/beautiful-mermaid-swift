import XCTest
@testable import BeautifulMermaid

final class ClassAndERParsingTests: XCTestCase {

    // MARK: - Class diagrams

    func testCompactRelationship() throws {
        let diagram: ClassDiagram = try Engine.payload("classDiagram\nA-->B: uses\nC<|--D")
        XCTAssertEqual(diagram.classes.map(\.id), ["A", "B", "C", "D"])
        XCTAssertEqual(diagram.relationships.map { [$0.from, $0.to, $0.label ?? ""] }, [["A", "B", "uses"], ["C", "D", ""]])
        XCTAssertTrue(diagram.classes.allSatisfy { $0.attributes.isEmpty && $0.methods.isEmpty })
    }

    func testOneLineBodies() throws {
        let diagram: ClassDiagram = try Engine.payload("classDiagram\nclass A { +int x; +run() }\nclass B{}\nclass C {}")
        XCTAssertEqual(diagram.classes.map(\.id), ["A", "B", "C"])
        XCTAssertEqual(diagram.classes[0].attributes.map(\.name), ["x"])
        XCTAssertEqual(diagram.classes[0].methods.map(\.name), ["run"])
    }

    func testClassifiersAreReadAfterTheParentheses() throws {
        let diagram: ClassDiagram = try Engine.payload("""
        classDiagram
          class A {
            +copy(char* p)
            +count()$ int
            +area()* float
          }
        """)
        let methods = diagram.classes[0].methods
        XCTAssertEqual(methods.map(\.name), ["copy", "count", "area"])
        XCTAssertEqual(methods.map(\.isAbstract), [false, false, true])
        XCTAssertEqual(methods.map(\.isStatic), [false, true, false])
        XCTAssertEqual(methods.map(\.type), [nil, "int", "float"])
    }

    // MARK: - ER diagrams

    func testEveryCardinalityInBothOrders() throws {
        let sides: [(left: String, right: String, name: String)] = [
            ("||", "||", "one"), ("|o", "o|", "zero-one"), ("}|", "|{", "many"), ("}o", "o{", "zero-many"),
        ]
        for left in sides {
            for right in sides {
                let source = "erDiagram\nCAR \(left.left)--\(right.right) PERSON : has"
                let diagram: ErDiagram = try Engine.payload(source)
                let relationship = try XCTUnwrap(diagram.relationships.first, source)
                XCTAssertEqual("\(relationship.cardinality1)", left.name, source)
                XCTAssertEqual("\(relationship.cardinality2)", right.name, source)
            }
        }
    }

    func testQuotedEntityNames() throws {
        let diagram: ErDiagram = try Engine.payload(#"erDiagram"# + "\n" + #""Order Line" ||--o{ ITEM : has"#)
        XCTAssertEqual(diagram.entities.map(\.label), ["Order Line", "ITEM"])
    }
}
