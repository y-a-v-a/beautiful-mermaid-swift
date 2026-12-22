// Ported from original/src/xychart/parser.ts
import Foundation

public enum XYChartParserError: Error, LocalizedError, Equatable {
    case invalidNumber(String, line: String)

    public var errorDescription: String? {
        switch self {
        case let .invalidNumber(value, line):
            return "'\(value)' is not a number in '\(line)'."
        }
    }
}

public func parseXYChart(_ lines: [String]) throws -> XYChart {
    var xAxis = XYAxis()
    var yAxis = XYAxis()
    var series: [XYChartSeries] = []
    var title: String?
    var horizontal = false

    for line in lines {
        // Header line — detect horizontal
        if line.range(of: #"^xychart(-beta)?\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            if line.range(of: #"\bhorizontal\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
                horizontal = true
            }
            continue
        }

        if let match = _groups(#"^title\s+(?:"([^"]+)"|(.+))$"#, line) {
            title = match[0] ?? match[1]
            continue
        }

        if let axis = _groups(#"^([xy])-axis\b\s*(.*)$"#, line), let name = axis[0] {
            let (label, rest) = _splitTitle(axis[1] ?? "")
            let categories = _listItems(rest)
            let range = _axisRange(rest)
            if name == "x" {
                if let label { xAxis.title = label }
                if let categories, !categories.isEmpty {
                    xAxis.categories = categories
                } else if let range {
                    xAxis.range = range
                }
            } else {
                if let label { yAxis.title = label }
                if let range {
                    // The scale and its ticks run from low to high.
                    yAxis.range = (min: min(range.min, range.max), max: max(range.min, range.max))
                }
            }
            continue
        }

        if let entry = _groups(#"^(bar|line)\b\s*(.*)$"#, line), let kind = entry[0].flatMap(XYSeriesType.init(rawValue:)) {
            guard let items = _listItems(_splitTitle(entry[1] ?? "").rest) else { continue }
            let data = try items.map { item -> Double in
                // Dropping a bad value would shift the rest onto the wrong categories.
                guard let value = _finiteDouble(item) else {
                    throw XYChartParserError.invalidNumber(item, line: line)
                }
                return value
            }
            series.append(XYChartSeries(type: kind, data: data))
            continue
        }
    }

    // Auto-derive y-axis range from data if not specified
    if yAxis.range == nil && !series.isEmpty {
        let allValues = series.flatMap { $0.data }
        var minVal = allValues.min() ?? 0
        var maxVal = allValues.max() ?? 0
        let span = maxVal - minVal == 0 ? 1 : maxVal - minVal
        minVal -= span * 0.1
        maxVal += span * 0.1
        if minVal > 0 && minVal < span * 0.5 { minVal = 0 }
        yAxis.range = (min: minVal, max: maxVal)
    }

    // Fallback y-axis range
    if yAxis.range == nil {
        yAxis.range = (min: 0, max: 100)
    }

    return XYChart(title: title, horizontal: horizontal, xAxis: xAxis, yAxis: yAxis, series: series)
}

// MARK: - Private helpers

/// Capture groups of the first match, without the whole match. Unmatched groups are nil.
private func _groups(_ pattern: String, _ text: String) -> [String?]? {
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    else {
        return nil
    }
    return (1..<match.numberOfRanges).map { index in
        Range(match.range(at: index), in: text).map { String(text[$0]) }
    }
}

/// Splits `"Title" rest` or `Title rest`, where rest is a `[list]`, a `min --> max` range or empty.
private func _splitTitle(_ text: String) -> (title: String?, rest: String) {
    if let quoted = _groups(#"^"([^"]*)"\s*(.*)$"#, text) {
        return (quoted[0], quoted[1] ?? "")
    }
    if let bare = _groups(#"^([^\s\["+\-.\d][^\["]*?)\s*(\[.*|[+-]?[\d.]\S*\s*-->.*)?$"#, text) {
        return (bare[0], bare[1] ?? "")
    }
    return (nil, text)
}

/// Items of a `[a, "b, c", d]` list, or nil when the text is not a list.
private func _listItems(_ text: String) -> [String]? {
    guard text.hasPrefix("[") else { return nil }

    var items: [String] = []
    var current = ""
    var isQuoted = false
    scan: for character in text.dropFirst() {
        switch character {
        case "\"":
            isQuoted.toggle()
        case "," where !isQuoted:
            items.append(current)
            current = ""
        case "]" where !isQuoted:
            break scan
        default:
            current.append(character)
        }
    }
    items.append(current)

    var trimmed = items.map { $0.trimmingCharacters(in: .whitespaces) }
    // Allows `[]` and a trailing comma.
    if trimmed.last == "" { trimmed.removeLast() }
    return trimmed
}

private func _axisRange(_ text: String) -> (min: Double, max: Double)? {
    let parts = text.components(separatedBy: "-->")
    guard parts.count == 2,
          let first = _finiteDouble(parts[0].trimmingCharacters(in: .whitespaces)),
          let last = _finiteDouble(parts[1].trimmingCharacters(in: .whitespaces))
    else {
        return nil
    }
    return (min: first, max: last)
}

/// `Double` also reads "nan", "inf" and overflowing literals, none of which can be plotted.
private func _finiteDouble(_ text: String) -> Double? {
    Double(text).flatMap { $0.isFinite ? $0 : nil }
}
