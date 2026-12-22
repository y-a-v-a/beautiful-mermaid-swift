import XCTest
@testable import BeautifulMermaid

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Tests of the Core Graphics renderer, which look at the pixels it draws.
final class ImageRenderingTests: XCTestCase {

    /// The pixels of an image, with the first row at the top.
    private struct Bitmap {
        let width: Int
        let height: Int
        private let bytes: [UInt8]

        init(_ image: CGImage) throws {
            width = image.width
            height = image.height
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let context = try XCTUnwrap(CGContext(
                data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            context.flush()
            self.bytes = bytes
        }

        func pixel(_ x: Int, _ y: Int) -> [UInt8] {
            let start = (y * width + x) * 4
            return Array(bytes[start..<start + 4])
        }

        /// The rectangle around all pixels that satisfy the condition, or `nil` when there are none.
        func bounds(where matches: ([UInt8]) -> Bool) -> CGRect? {
            var bounds: CGRect?
            for y in 0..<height {
                for x in 0..<width where matches(pixel(x, y)) {
                    let rect = CGRect(x: x, y: y, width: 1, height: 1)
                    bounds = bounds?.union(rect) ?? rect
                }
            }
            return bounds
        }

        func count(where matches: ([UInt8]) -> Bool) -> Int {
            stride(from: 0, to: bytes.count, by: 4).filter { matches(Array(bytes[$0..<$0 + 4])) }.count
        }
    }

    private let whiteTheme = DiagramTheme(background: BMColor(hex: "#ffffff"), foreground: BMColor(hex: "#000000"))

    private func bitmap(_ source: String, theme: DiagramTheme? = nil, scale: CGFloat = 1) throws -> Bitmap {
        let image = try XCTUnwrap(MermaidRenderer.renderImage(source: source, theme: theme ?? whiteTheme, scale: scale))
        return try Bitmap(XCTUnwrap(image.cgImage))
    }

    private func isReddish(_ pixel: [UInt8]) -> Bool { pixel[3] > 200 && pixel[0] > 200 && pixel[1] < 90 && pixel[2] < 90 }
    private func isGreenish(_ pixel: [UInt8]) -> Bool { pixel[3] > 200 && pixel[1] > 100 && pixel[0] < 90 && pixel[2] < 90 }
    private func isDark(_ pixel: [UInt8]) -> Bool { pixel[3] > 200 && pixel[0] < 100 && pixel[1] < 100 && pixel[2] < 100 }

    // MARK: - Orientation and size

    func testFirstNodeIsAtTheTop() throws {
        let bitmap = try bitmap("graph TD\nA --> B\nstyle A fill:#ff0000\nstyle B fill:#008000")
        let first = try XCTUnwrap(bitmap.bounds(where: isReddish))
        let second = try XCTUnwrap(bitmap.bounds(where: isGreenish))
        XCTAssertLessThan(first.maxY, second.minY)
    }

    func testTextIsUpright() throws {
        let white = BMColor(hex: "#ffffff")
        let redText = DiagramTheme(
            background: white, foreground: BMColor(hex: "#ff0000"),
            line: white, accent: white, muted: white, surface: white, border: white
        )
        for source in ["graph TD\nA[T]", "xychart-beta\ntitle \"T\"\nbar [1, 2]"] {
            // The bar of a T is wide and at the top.
            let bitmap = try bitmap(source, theme: redText, scale: 8)
            let text = try XCTUnwrap(bitmap.bounds(where: isReddish), source)
            func widthOfRow(_ y: Int) -> Int { (0..<bitmap.width).filter { isReddish(bitmap.pixel($0, y)) }.count }
            XCTAssertGreaterThan(widthOfRow(Int(text.minY) + 3), 2 * widthOfRow(Int(text.maxY) - 4), source)
        }
    }

    func testImageWithSizeUsesTheScale() throws {
        let renderer = MermaidImageRenderer(theme: whiteTheme)
        renderer.scale = 3
        let image = try XCTUnwrap(renderer.renderImage(from: "graph TD\nA --> B", size: CGSize(width: 100, height: 50)))
        XCTAssertEqual(image.size, CGSize(width: 100, height: 50))
        XCTAssertEqual(image.cgImage?.width, 300)
        XCTAssertEqual(image.cgImage?.height, 150)
    }

    func testSizeThatCannotBeDrawnGivesNoImage() throws {
        for size in [CGSize.zero, CGSize(width: CGFloat.nan, height: 10), CGSize(width: CGFloat.infinity, height: 10)] {
            XCTAssertNil(try MermaidRenderer.renderImage(source: "graph TD\nA --> B", size: size))
        }
    }

    // MARK: - Colors

    func testStylesAcceptCSSColors() throws {
        for color in ["red", "#f00", "#ff0000", "rgb(255, 0, 0)"] {
            let bitmap = try bitmap("graph TD\nA[ ]\nstyle A fill:\(color)")
            XCTAssertGreaterThan(bitmap.count(where: isReddish), 500, color)
        }
    }

    func testStyleThatIsNotAColorIsIgnored() throws {
        let bitmap = try bitmap("graph TD\nA[ ]\nstyle A fill:notacolor")
        XCTAssertLessThan(bitmap.count(where: isDark), 100)
    }

    func testGrayscaleThemeColors() throws {
        // `.black` has a gray and an alpha component, not red, green and blue.
        let bitmap = try bitmap(
            "xychart-beta\nx-axis [a, b]\ny-axis 0 --> 10\nbar [8, 9]",
            theme: DiagramTheme(background: .white, foreground: .black)
        )
        let colored = bitmap.count { pixel in Int(pixel.prefix(3).max()!) - Int(pixel.prefix(3).min()!) > 20 }
        XCTAssertEqual(colored, 0)
    }

    func testTransparentTheme() throws {
        let theme = whiteTheme.withTransparent()
        XCTAssertEqual(try bitmap("graph TD\nA --> B", theme: theme).pixel(0, 0)[3], 0)
        XCTAssertFalse(try MermaidRenderer.renderSVG(source: "graph TD\nA --> B", theme: theme).contains("background:"))
    }

    func testHexRoundTrip() {
        for hex in ["#000000", "#7AA2F7", "#C0CAF5", "#FFFFFF"] {
            XCTAssertEqual(BMColor(hex: hex).hexString, hex)
        }
    }

    // MARK: - Labels

    func testFormattingTagsAreNotDrawn() {
        let labels = LabelRenderer()
        let font = RenderConfig.shared.nodeLabelFont()
        XCTAssertEqual(labels.measureText("<u>word</u>", font: font).width, labels.measureText("word", font: font).width)
        XCTAssertGreaterThan(labels.measureText("<b>word</b>", font: font).width, labels.measureText("word", font: font).width)
        XCTAssertGreaterThan(labels.measureText("a\nb", font: font).height, labels.measureText("a", font: font).height)
    }

    /// Text used to go to the current UIKit or AppKit context instead of the one passed in.
    func testTextIsDrawnInTheGivenContext() throws {
        func makeContext() throws -> CGContext {
            let context = try XCTUnwrap(CGContext(
                data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.translateBy(x: 0, y: 100)
            context.scaleBy(x: 1, y: -1)
            return context
        }
        let current = try makeContext(), given = try makeContext()

        #if canImport(UIKit)
        UIGraphicsPushContext(current)
        defer { UIGraphicsPopContext() }
        #else
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: current, flipped: true)
        defer { NSGraphicsContext.current = previous }
        #endif

        LabelRenderer().drawText(
            "text", at: CGPoint(x: 100, y: 50), context: given,
            color: BMColor(hex: "#ff0000"), font: .systemFont(ofSize: 30)
        )
        XCTAssertGreaterThan(try Bitmap(XCTUnwrap(given.makeImage())).count(where: isReddish), 0)
        XCTAssertEqual(try Bitmap(XCTUnwrap(current.makeImage())).count(where: { $0[3] > 0 }), 0)
    }

    // MARK: - Sequence diagrams

    func testActivationIsCenteredOnItsLifeline() throws {
        let theme = DiagramTheme(
            background: BMColor(hex: "#ffffff"), foreground: BMColor(hex: "#ffffff"),
            line: BMColor(hex: "#ffffff"), accent: BMColor(hex: "#ffffff"), muted: BMColor(hex: "#ffffff"),
            surface: BMColor(hex: "#ff0000"), border: BMColor(hex: "#ff0000")
        )
        let source = "sequenceDiagram\nA->>+B: go\nB-->>-A: done"
        let layout = try MermaidRenderer.layout(source)
        let lifeline = try XCTUnwrap(layout.seqLifelines.last)
        let activation = try XCTUnwrap(layout.seqActivations.first)

        let bitmap = try bitmap(source, theme: theme)
        let row = Int((activation.topY + activation.bottomY) / 2)
        let red = (0..<bitmap.width).filter { isReddish(bitmap.pixel($0, row)) }
        XCTAssertEqual(Double(try XCTUnwrap(red.first) + XCTUnwrap(red.last) + 1) / 2, lifeline.x, accuracy: 1)
    }
}
