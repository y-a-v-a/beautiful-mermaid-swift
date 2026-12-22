import Foundation
import XCTest
@testable import BeautifulMermaid

final class StaticSVGTests: XCTestCase {

    private let options = RenderOptions(
        bg: "#FFFFFF", fg: "#000000", line: "#111111", accent: "#222222",
        muted: "#333333", surface: "#444444", border: "#555555"
    )

    private func resolved(_ source: String) throws -> String {
        StaticSVG.resolve(try renderMermaidSVG(source, options))
    }

    /// One diagram of each type.
    private let sources = [
        "graph TD\nsubgraph S\nA -->|x| B\nend",
        "stateDiagram-v2\n[*] --> A\nA --> [*]",
        "sequenceDiagram\nloop x\nA->>B: hi\nNote over A: n\nend",
        "classDiagram\nclass A {\n+int x\n}\nA <|-- B : is",
        "erDiagram\nA ||--o{ B : has\nA {\nint id PK\n}",
        "xychart-beta\nx-axis [a, b]\nbar [1, 2]\nline [2, 1]",
    ]

    /// Viewing an SVG used to load its fonts from Google.
    func testNothingIsLoadedFromAServer() throws {
        for source in sources {
            for svg in [try renderMermaidSVG(source, options), try resolved(source)] {
                let text = svg.replacingOccurrences(of: "http://www.w3.org/2000/svg", with: "")
                XCTAssertFalse(text.contains("@import"), source)
                XCTAssertFalse(text.contains("//"), source)
            }
        }
    }

    func testEveryPaintIsAPlainColor() throws {
        let paint = try NSRegularExpression(pattern: #"\s(?:fill|stroke)="([^"]*)""#)
        for source in sources {
            let svg = try resolved(source)
            XCTAssertFalse(svg.contains("var("), source)
            XCTAssertFalse(svg.contains("color-mix("), source)
            for match in paint.matches(in: svg, range: NSRange(svg.startIndex..., in: svg)) {
                let value = String(svg[Range(match.range(at: 1), in: svg)!])
                XCTAssertNotNil(CSSColor(value), "\(value) in \(source)")
            }
        }
    }

    func testDerivedColorsAreMixed() throws {
        // The group header is 5% foreground on the background.
        XCTAssertTrue(try resolved("graph TD\nsubgraph S\nA\nend").contains(##"fill="#F2F2F2""##))
    }

    func testLabelsThatLookLikeCSSStayAsTheyAre() throws {
        for label in ["--x: var(--x)", "--bg: red", "--fg:", "var(--fg)", "color-mix(in srgb, red, blue)"] {
            let svg = try resolved("graph TD\nA[\"\(label)\"] --> B")
            XCTAssertTrue(svg.contains(">\(label)</text>"), label)
            XCTAssertTrue(svg.contains("--bg:#FFFFFF"), label)
        }
    }

    func testUnknownAndCircularProperties() {
        let svg = #"<svg style="--a:var(--b);--b:var(--a)"><rect fill="var(--a)" stroke="var(--c, red)" color="var(--d)"/></svg>"#
        let rect = ##"<rect fill="#666666" stroke="red" color="#666666"/>"##
        XCTAssertTrue(StaticSVG.resolve(svg).contains(rect), StaticSVG.resolve(svg))
    }
}

final class CSSColorTests: XCTestCase {

    func testNotations() {
        let red = CSSColor(red: 1, green: 0, blue: 0)
        for text in ["#f00", "#ff0000", "ff0000", "#F00F", "#ff0000ff", "red", " RED ", "rgb(255, 0, 0)", "rgb(100% 0% 0%)", "rgba(255,0,0,1)"] {
            XCTAssertEqual(CSSColor(text), red, text)
        }
        XCTAssertEqual(CSSColor("rgba(0, 0, 0, 0.5)")?.alpha, 0.5)
        XCTAssertEqual(CSSColor("none"), .transparent)
        XCTAssertEqual(CSSColor("transparent"), .transparent)
        XCTAssertEqual(CSSColor("rebeccapurple")?.cssText, "#663399")
    }

    func testTextThatIsNotAColor() {
        for text in ["", "#", "#ff", "#fffff", "#ggg", "notacolor", "rgb(1, 2)", "rgb(a, b, c)", "rgb(nan, 0, 0)", "url(#x)"] {
            XCTAssertNil(CSSColor(text), text)
        }
    }

    func testMixing() {
        let black = CSSColor(red: 0, green: 0, blue: 0), white = CSSColor(red: 1, green: 1, blue: 1)
        XCTAssertEqual(CSSColor.mix(black, white, firstWeight: 0.2).cssText, "#CCCCCC")
        XCTAssertEqual(CSSColor.mix(black, .transparent, firstWeight: 0.2).cssText, "rgba(0, 0, 0, 0.2)")
    }
}
