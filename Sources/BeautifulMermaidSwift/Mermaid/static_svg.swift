import Foundation

/// Rewrites rendered SVG so that it needs neither CSS custom properties nor `color-mix()`. The SVG
/// rasterizers of AppKit and UIKit, and many other tools, support neither.
///
/// Labels are user input and may look like CSS. So only the style sheets and the paint attributes are
/// rewritten; text and `data-` attributes stay as they are.
enum StaticSVG {
    private static let paintAttributes: Set<String> = [
        "fill", "stroke", "style", "color", "stop-color", "flood-color",
    ]

    static func resolve(_ svg: String) -> String {
        let resolver = Resolver(variables: variables(in: svg))
        var output = ""
        output.reserveCapacity(svg.utf8.count)

        var rest = svg[...]
        while let open = rest.firstIndex(of: "<") {
            output += rest[..<open]
            rest = rest[open...]
            let tagEnd = endOfTag(in: rest)
            let tag = rest[..<tagEnd]
            output += resolvePaint(in: tag, with: resolver)
            rest = rest[tagEnd...]

            if isStyleTag(tag), let close = rest.range(of: "</style>") {
                output += resolver.resolve(rest[..<close.lowerBound])
                rest = rest[close.lowerBound...]
            }
        }
        return output + rest
    }

    // MARK: - Markup

    private static func isStyleTag(_ tag: Substring) -> Bool {
        tag == "<style>" || tag.hasPrefix("<style ")
    }

    /// The index after the `>` that ends the tag at the start of `text`.
    private static func endOfTag(in text: Substring) -> Substring.Index {
        var isQuoted = false
        for index in text.indices {
            switch text[index] {
            case "\"": isQuoted.toggle()
            case ">" where !isQuoted: return text.index(after: index)
            default: break
            }
        }
        return text.endIndex
    }

    private static func resolvePaint(in tag: Substring, with resolver: Resolver) -> String {
        guard tag.contains("(") else { return String(tag) }
        var output = ""
        var rest = tag
        while let equals = rest.range(of: "=\""), let quote = rest[equals.upperBound...].firstIndex(of: "\"") {
            let name = rest[..<equals.lowerBound].split(whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
            let value = rest[equals.upperBound..<quote]
            output += rest[..<equals.upperBound]
            output += paintAttributes.contains(name) ? resolver.resolve(value) : String(value)
            output += "\""
            rest = rest[rest.index(after: quote)...]
        }
        return output + rest
    }

    // MARK: - Custom properties

    /// The custom properties of the `<svg>` element: its `style` attribute goes before `svg { }` rules.
    private static func variables(in svg: String) -> [String: String] {
        var variables: [String: String] = [:]
        var rest = svg[...]
        while let tag = rest.range(of: "<style") {
            let css = rest[tag.upperBound...]
            guard let start = css.firstIndex(of: ">"), let end = css.range(of: "</style>") else { break }
            for rule in withoutComments(css[css.index(after: start)..<end.lowerBound]).split(separator: "}") {
                // `@import` statements end in a semicolon and stand before the selector.
                guard let brace = rule.firstIndex(of: "{"),
                      let selector = rule[..<brace].split(separator: ";", omittingEmptySubsequences: false).last,
                      selector.trimmingCharacters(in: .whitespacesAndNewlines) == "svg" else { continue }
                variables.merge(declarations(in: rule[rule.index(after: brace)...])) { _, new in new }
            }
            rest = rest[end.upperBound...]
        }
        if let open = svg.range(of: "<svg") {
            let tag = svg[open.lowerBound..<endOfTag(in: svg[open.lowerBound...])]
            if let start = tag.range(of: " style=\""), let end = tag[start.upperBound...].firstIndex(of: "\"") {
                variables.merge(declarations(in: tag[start.upperBound..<end])) { _, new in new }
            }
        }
        return variables
    }

    private static func declarations(in css: Substring) -> [String: String] {
        var result: [String: String] = [:]
        for declaration in css.split(separator: ";") {
            guard let colon = declaration.firstIndex(of: ":") else { continue }
            let name = declaration[..<colon].trimmingCharacters(in: .whitespacesAndNewlines)
            guard name.hasPrefix("--") else { continue }
            result[name] = declaration[declaration.index(after: colon)...]
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return result
    }

    private static func withoutComments(_ css: Substring) -> Substring {
        var output = ""
        var rest = css
        while let open = rest.range(of: "/*"), let close = rest[open.upperBound...].range(of: "*/") {
            output += rest[..<open.lowerBound]
            rest = rest[close.upperBound...]
        }
        return Substring(output + rest)
    }

    // MARK: - Values

    private struct Resolver {
        /// Stands in for a property that is not defined, or that is defined in terms of itself.
        private static let unknown = "#666666"

        let variables: [String: String]

        /// Replaces every `var()` and `color-mix()` in a CSS value or style sheet.
        func resolve(_ css: Substring, inside names: Set<String> = []) -> String {
            var output = ""
            var rest = css
            while let call = nextCall(in: rest) {
                output += rest[..<call.start]
                output += call.isVariable
                    ? variable(call.arguments, inside: names)
                    : mix(call.arguments, inside: names)
                rest = rest[call.end...]
            }
            return output + rest
        }

        private struct Call {
            var isVariable: Bool
            var start: Substring.Index
            var arguments: [Substring]
            var end: Substring.Index
        }

        private func nextCall(in css: Substring) -> Call? {
            let candidates = ["var(", "color-mix("].compactMap { name in
                css.range(of: name).map { (name: name, range: $0) }
            }
            guard let next = candidates.min(by: { $0.range.lowerBound < $1.range.lowerBound }) else { return nil }

            var arguments: [Substring] = []
            var argumentStart = next.range.upperBound
            var depth = 0
            for index in css[next.range.upperBound...].indices {
                switch css[index] {
                case "(":
                    depth += 1
                case "," where depth == 0:
                    arguments.append(css[argumentStart..<index])
                    argumentStart = css.index(after: index)
                case ")" where depth == 0:
                    arguments.append(css[argumentStart..<index])
                    return Call(
                        isVariable: next.name == "var(",
                        start: next.range.lowerBound,
                        arguments: arguments,
                        end: css.index(after: index)
                    )
                case ")":
                    depth -= 1
                default:
                    break
                }
            }
            return nil
        }

        private func variable(_ arguments: [Substring], inside names: Set<String>) -> String {
            let name = arguments[0].trimmingCharacters(in: .whitespacesAndNewlines)
            if let value = variables[name], !names.contains(name) {
                return resolve(value[...], inside: names.union([name]))
            }
            guard arguments.count > 1 else { return Self.unknown }
            return resolve(arguments.dropFirst().joined(separator: ",")[...], inside: names)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        /// `color-mix(in srgb, a 30%, b)`. Without a percentage, a color gets what the other one leaves.
        private func mix(_ arguments: [Substring], inside names: Set<String>) -> String {
            guard arguments.count == 3 else { return Self.unknown }
            let parts = arguments.dropFirst().map { argument -> (color: String, share: Double?) in
                let text = resolve(argument, inside: names).trimmingCharacters(in: .whitespacesAndNewlines)
                guard text.hasSuffix("%"), let space = text.lastIndex(of: " "),
                      let percentage = Double(text[text.index(after: space)...].dropLast()) else {
                    return (text, nil)
                }
                return (text[..<space].trimmingCharacters(in: .whitespacesAndNewlines), percentage)
            }
            let first = parts[0].share ?? parts[1].share.map { 100 - $0 } ?? 50
            let second = parts[1].share ?? 100 - first
            guard let a = CSSColor(parts[0].color), let b = CSSColor(parts[1].color), first + second > 0 else {
                return Self.unknown
            }
            return CSSColor.mix(a, b, firstWeight: first / (first + second)).cssText
        }
    }
}
