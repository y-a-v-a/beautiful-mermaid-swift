import XCTest
@testable import BeautifulMermaid

final class XYChartTests: XCTestCase {

    private func chart(_ body: String) throws -> XYChart {
        try Engine.payload("xychart-beta\n" + body)
    }

    // MARK: - Parsing

    func testValueThatIsNotANumberThrows() {
        for value in ["n/a", "nan", "inf", "1e999", ""] {
            XCTAssertThrowsError(try chart("x-axis [a, b, c]\nbar [10, \(value), 30]"), value) { error in
                guard case XYChartParserError.invalidNumber? = error as? XYChartParserError else {
                    return XCTFail("Unexpected error \(error)")
                }
            }
        }
    }

    func testQuotedCategoriesAndTitles() throws {
        let chart = try chart("""
        title "Sales [2024]"
        x-axis "Region" ["North, East", South]
        bar "Units" [1, 2]
        """)
        XCTAssertEqual(chart.title, "Sales [2024]")
        XCTAssertEqual(chart.xAxis.categories, ["North, East", "South"])
        XCTAssertEqual(chart.series.map(\.data), [[1, 2]])
    }

    // MARK: - Layout

    func testRangeTooNarrowForDoublePrecision() throws {
        // Adding a tick step to values this large gives the same value, which used to loop forever.
        let source = "xychart-beta\ny-axis 100000000000000000 --> 100000000000000016\nbar [100000000000000000]"
        XCTAssertLessThan(try XCTUnwrap(Engine.layout(source).xyChartData).yAxis.ticks.count, 30)
    }

    func testTickLabelsAreDistinct() throws {
        for range in ["0 --> 0.1", "10 --> 12", "1000 --> 1003", "-0.02 --> 0.02"] {
            let layout = try Engine.layout("xychart-beta\nx-axis [a]\ny-axis \(range)\nbar [0]")
            let labels = try XCTUnwrap(layout.xyChartData).yAxis.ticks.map(\.label)
            XCTAssertEqual(Set(labels).count, labels.count, "\(range): \(labels)")
        }
    }

    func testSeriesOfDifferentLengths() throws {
        let source = "xychart-beta\nbar [1, 2]\nline [1, 2, 3, 4]"
        let chart = try XCTUnwrap(Engine.layout(source).xyChartData)
        XCTAssertEqual(chart.bars.count, 2)
        XCTAssertEqual(chart.lines.first?.points.count, 4)
    }

    func testReversedRange() throws {
        let source = "xychart-beta\nx-axis [a, b]\ny-axis 10 --> 0\nbar [2, 8]"
        let chart = try XCTUnwrap(Engine.layout(source).xyChartData)
        XCTAssertEqual(chart.bars.map { $0.height > 0 }, [true, true])
        XCTAssertLessThan(chart.bars[0].height, chart.bars[1].height)
    }

    // MARK: - ASCII

    func testASCIIWithMoreValuesThanCategories() throws {
        XCTAssertTrue(try Engine.ascii("xychart-beta\nx-axis [a, b]\ny-axis 0 --> 10\nline [1, 5, 9]").contains("a"))
    }

    func testASCIIWithValueFarOutsideTheAxis() throws {
        XCTAssertFalse(try Engine.ascii("xychart-beta\nx-axis [a]\ny-axis 0 --> 1\nbar [1000000000000]").isEmpty)
    }
}
