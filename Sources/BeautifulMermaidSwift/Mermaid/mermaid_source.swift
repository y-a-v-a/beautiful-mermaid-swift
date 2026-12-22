import Foundation

/// Source handling shared by the SVG, ASCII and image entry points: entity
/// decoding, statement splitting and diagram type detection.
enum MermaidSource {
    enum Kind {
        case flowchart
        case state
        case sequence
        case classDiagram
        case er
        case xyChart
    }

    private static let entities: [String: String] = [
        "&lt;": "<",
        "&gt;": ">",
        "&quot;": "\"",
        "&apos;": "'",
        "&#39;": "'",
        "&amp;": "&",
    ]

    /// Decodes the entities Markdown renderers put into Mermaid source.
    /// This is a single pass, so `&amp;lt;` becomes `&lt;` and not `<`.
    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&"),
              let regex = try? NSRegularExpression(pattern: "&(?:lt|gt|quot|apos|#39|amp);")
        else {
            return text
        }
        let source = text as NSString
        var result = ""
        var cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            result += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let entity = source.substring(with: match.range)
            result += entities[entity] ?? entity
            cursor = match.range.location + match.range.length
        }
        return result + source.substring(from: cursor)
    }

    /// Splits source into trimmed statements, dropping blank lines and `%%` comments.
    ///
    /// A `;` ends a statement unless it is part of a label. Where labels can live depends
    /// on the diagram: flowcharts have bracketed ones, class bodies have braces, and
    /// sequence messages are plain text running to the end of the line.
    static func statements(in text: String) -> [String] {
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("%%") }
        guard let header = lines.first else { return [] }

        let kind = self.kind(ofHeader: header)
        let brackets: [Character: Character]
        switch kind {
        case .flowchart, .state:
            brackets = ["[": "]", "(": ")", "{": "}", "|": "|"]
        case .classDiagram:
            brackets = ["{": "}"]
        case .sequence, .er, .xyChart:
            brackets = [:]
        }

        var result: [String] = []
        for line in lines {
            var parts = _splitAtSemicolons(line, brackets: brackets)
            if kind == .sequence {
                parts = _rejoinSequenceText(parts)
            }
            result += parts
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && !$0.hasPrefix("%%") }
        }
        return result
    }

    static func kind(of statements: [String]) -> Kind {
        kind(ofHeader: statements.first ?? "")
    }

    private static func kind(ofHeader header: String) -> Kind {
        let name = header.lowercased().prefix { $0.isLetter }
        switch name {
        case "sequencediagram": return .sequence
        case "classdiagram": return .classDiagram
        case "erdiagram": return .er
        case "xychart": return .xyChart
        case "statediagram": return .state
        default: return .flowchart
        }
    }

    private static func _splitAtSemicolons(_ line: String, brackets: [Character: Character]) -> [String] {
        guard line.contains(";") else { return [line] }

        let characters = Array(line)
        var parts: [String] = []
        var current = ""
        var openClosers: [Character] = []
        var index = 0

        while index < characters.count {
            let character = characters[index]
            if character == "\"", let close = characters[(index + 1)...].firstIndex(of: "\"") {
                current += String(characters[index...close])
                index = close + 1
                continue
            }
            if character == ";", openClosers.isEmpty {
                parts.append(current)
                current = ""
                index += 1
                continue
            }
            if character == openClosers.last {
                openClosers.removeLast()
            } else if let closer = brackets[character], characters[(index + 1)...].contains(closer) {
                openClosers.append(closer)
            }
            current.append(character)
            index += 1
        }
        parts.append(current)
        return parts
    }

    /// Message and note text is free-form, so `A->>B: wait; retry` is one message. A `;`
    /// only separates statements when what follows it reads as a statement.
    private static func _rejoinSequenceText(_ parts: [String]) -> [String] {
        let keyword = "participant|actor|note|loop|alt|opt|par|critical|break|rect|else|and|option|end|activate|deactivate"
        let statement = "^\\s*(?:(?:\(keyword))\\b|[^:]+?-{1,2}(?:>>|>|x|\\))[^:]+:)"
        var result: [String] = []
        for part in parts {
            let startsStatement = part.range(of: statement, options: [.regularExpression, .caseInsensitive]) != nil
            if result.isEmpty || result[result.count - 1].range(of: ":") == nil || startsStatement {
                result.append(part)
            } else {
                result[result.count - 1] += ";" + part
            }
        }
        return result
    }
}
