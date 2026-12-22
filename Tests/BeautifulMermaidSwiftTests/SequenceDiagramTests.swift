import XCTest
@testable import BeautifulMermaid

final class SequenceDiagramTests: XCTestCase {

    private func parse(_ body: String) throws -> SequenceDiagram {
        try Engine.payload("sequenceDiagram\n" + body)
    }

    private func rect(_ note: PositionedSequenceNote) -> CGRect {
        CGRect(x: note.x, y: note.y, width: note.width, height: note.height)
    }

    // MARK: - Parsing

    func testActorNamesThatStartWithAKeyword() throws {
        let diagram = try parse("optimizer->>android: go\nendpoint-->>loopback: done")
        XCTAssertEqual(diagram.actors.map(\.id), ["optimizer", "android", "endpoint", "loopback"])
        XCTAssertEqual(diagram.messages.map(\.label), ["go", "done"])
        XCTAssertTrue(diagram.blocks.isEmpty)
    }

    func testActorNamesWithHyphensAndSpaces() throws {
        let diagram = try parse("api-xray->>Web Client: hi")
        XCTAssertEqual(diagram.actors.map(\.id), ["api-xray", "Web Client"])
    }

    func testAliasAfterFirstUse() throws {
        let diagram = try parse("A->>B: hi\nparticipant A as Alice")
        XCTAssertEqual(diagram.actors.map(\.label), ["Alice", "B"])
    }

    func testLineBreaksInMessages() throws {
        XCTAssertEqual(try parse("A->>B: one<br/>two").messages.map(\.label), ["one\ntwo"])
    }

    // MARK: - Layout

    func testActivateAndDeactivateStatements() throws {
        let layout = try Engine.layout("sequenceDiagram\nA->>B: go\nactivate B\nB-->>A: done\ndeactivate B")
        XCTAssertEqual(layout.seqActivations.map(\.actorId), ["B"])
        XCTAssertGreaterThan(try XCTUnwrap(layout.seqActivations.first).bottomY, layout.seqActivations[0].topY)
    }

    func testActivationSpansNotes() throws {
        let start = "sequenceDiagram\nA->>B: start\n"
        for body in ["activate B\nNote over B: working\ndeactivate B", "activate B\nNote over B: working<br/>hard<br/>today"] {
            let layout = try Engine.layout(start + body)
            let activation = try XCTUnwrap(layout.seqActivations.first)
            let note = try XCTUnwrap(layout.seqNotes.first)
            XCTAssertLessThanOrEqual(activation.topY, note.y, body)
            XCTAssertGreaterThanOrEqual(activation.bottomY, note.y + note.height, body)
        }

        // An activation that starts after the note starts below it, and is never upside down.
        let layout = try Engine.layout(start + "Note over B: before\nactivate B\nB-->>A: done\ndeactivate B\nNote over B: after\nactivate B")
        XCTAssertGreaterThanOrEqual(layout.seqActivations[0].topY, layout.seqNotes[0].y + layout.seqNotes[0].height)
        XCTAssertTrue(layout.seqActivations.allSatisfy { $0.bottomY >= $0.topY })
    }

    func testNotesDoNotOverlapEachOtherOrTheNextMessage() throws {
        let layout = try Engine.layout("""
        sequenceDiagram
          A->>B: one
          Note over B: first
          Note over B: second<br/>with two lines
          A->>B: two
        """)
        let notes = layout.seqNotes.map(rect)
        XCTAssertEqual(notes.count, 2)
        XCTAssertGreaterThanOrEqual(notes[1].minY, notes[0].maxY)
        XCTAssertGreaterThan(try XCTUnwrap(layout.sequenceMessages).last?.y ?? 0, notes[1].maxY)
    }

    func testNoteAfterTheLastMessageStaysInTheDiagram() throws {
        let layout = try Engine.layout("sequenceDiagram\nA->>B: one\nNote right of B: a<br/>b<br/>c<br/>d")
        let note = try XCTUnwrap(layout.seqNotes.first.map(rect))
        XCTAssertLessThanOrEqual(note.maxY, layout.height)
        XCTAssertLessThanOrEqual(note.maxX, layout.width)
    }

    func testNestedBlocksStayInsideTheOuterBlock() throws {
        let layout = try Engine.layout("""
        sequenceDiagram
          loop outer
            alt inner
              A->>B: one
              Note over A: inside
            else other
              B->>A: two
            end
          end
          A->>B: after
        """)
        let blocks = try XCTUnwrap(layout.sequenceBlocks)
            .map { ($0.type, CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height)) }
        let outer = try XCTUnwrap(blocks.first { $0.0 == "loop" }).1
        let inner = try XCTUnwrap(blocks.first { $0.0 == "alt" }).1
        XCTAssertTrue(outer.contains(inner))
        XCTAssertGreaterThanOrEqual(inner.minY - outer.minY, 18, "The inner block hides the header of the outer one")
        XCTAssertTrue(inner.contains(try XCTUnwrap(layout.seqNotes.first.map(rect))))
        XCTAssertGreaterThan(try XCTUnwrap(layout.sequenceMessages?.last).y, outer.maxY)
    }

    func testLongLabelFitsInTheDiagram() throws {
        let label = String(repeating: "long label ", count: 12)
        let layout = try Engine.layout("sequenceDiagram\nA->>B: \(label)\nB->>B: \(label)")
        let width = original_src_text_metrics.measureTextWidth(label, fontSize: 11, fontWeight: 400)
        let actors = try XCTUnwrap(layout.sequenceActors)
        XCTAssertGreaterThan(actors[1].x - actors[0].x, width * 0.9)
        XCTAssertGreaterThan(layout.width - actors[1].x, width)
    }

    // MARK: - ASCII

    func testASCIIShowsNoteBeforeTheFirstMessage() throws {
        XCTAssertTrue(try Engine.ascii("sequenceDiagram\nNote over A: early\nA->>B: hi").contains("early"))
    }
}
