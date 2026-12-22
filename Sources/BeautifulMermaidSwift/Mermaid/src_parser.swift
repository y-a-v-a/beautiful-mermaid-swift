// Ported from original/src/parser.ts
import Foundation
import ElkSwift

private typealias ParsedDirection = original_src_types.Direction
private typealias ParsedNodeShape = original_src_types.NodeShape
private typealias ParsedEdgeStyle = original_src_types.EdgeStyle
private typealias ParsedNode = original_src_types.MermaidNode
private typealias ParsedEdge = original_src_types.MermaidEdge
private typealias ParsedSubgraph = original_src_types.MermaidSubgraph
private typealias ParsedGraph = original_src_types.MermaidGraph

public enum FlowchartParserError: Error, LocalizedError, Equatable {
    case emptyDiagram
    case invalidHeader(String)

    public var errorDescription: String? {
        switch self {
        case .emptyDiagram:
            return "The diagram source is empty."
        case let .invalidHeader(found):
            return "Unknown diagram header '\(found)'. Expected 'graph', 'flowchart' or 'stateDiagram-v2', optionally followed by a direction (TD, TB, LR, RL, BT)."
        }
    }
}

private struct _WorkingGraph {
    var direction: ParsedDirection
    var nodesById: [String: ParsedNode] = [:]
    var nodeOrder: [String] = []
    var edges: [ParsedEdge] = []
    var subgraphs: [ParsedSubgraph] = []
    var subgraphIds: Set<String> = []
    /// The subgraph each node belongs to. A node lives in one subgraph only.
    var nodeOwners: [String: ParsedSubgraph] = [:]
    var placedSubgraphs: Set<ObjectIdentifier> = []
    var classDefs: [String: [String: String]] = [:]
    var classAssignments: [String: String] = [:]
    var nodeStyles: [String: [String: String]] = [:]
    /// Maps edge indices (or -1 for 'default') to inline styles from `linkStyle` directives
    var linkStyles: [Int: [String: String]] = [:]

    mutating func upsertNode(_ node: ParsedNode) {
        if nodesById[node.id] == nil {
            nodeOrder.append(node.id)
        }
        nodesById[node.id] = node
    }

    mutating func mergeNodeStyle(_ id: String, _ props: [String: String]) {
        var merged = nodeStyles[id] ?? [:]
        for (k, v) in props {
            merged[k] = v
        }
        nodeStyles[id] = merged
    }

    /// Files a finished subgraph under its parent, or at the top level.
    mutating func closeSubgraph(_ stack: inout [ParsedSubgraph]) {
        guard let completed = stack.popLast() else { return }
        completed.nodeIds.removeAll { id in
            nodeOwners[id].map { $0 !== completed } ?? false
        }
        for id in completed.nodeIds {
            nodeOwners[id] = completed
        }
        // A composite state that was opened again already has its place in the tree.
        guard placedSubgraphs.insert(ObjectIdentifier(completed)).inserted else { return }
        if let parent = stack.last {
            parent.children.append(completed)
        } else {
            subgraphs.append(completed)
        }
    }

    func toParsedGraph() -> ParsedGraph {
        let nodesInOrder: [(id: String, node: ParsedNode)] = nodeOrder.compactMap { id in
            guard let node = nodesById[id] else { return nil }
            return (id: id, node: node)
        }
        return ParsedGraph(
            direction: direction,
            nodesInOrder: nodesInOrder,
            edges: edges,
            subgraphs: subgraphs,
            classDefs: classDefs,
            classAssignments: classAssignments,
            nodeStyles: nodeStyles,
            linkStyles: linkStyles
        )
    }
}

private struct _ConsumedNode {
    var id: String
    var remaining: String
}

private struct _ConsumedNodeGroup {
    var ids: [String]
    var remaining: String
}

/// Compiles a pattern literal. A pattern that does not compile is a bug in this file.
private func _regex(_ pattern: String) -> NSRegularExpression {
    do {
        return try NSRegularExpression(pattern: pattern)
    } catch {
        preconditionFailure("Invalid regex pattern: \(pattern)")
    }
}

/// Matches a link with an optional `|label|`. Links may be longer than the minimum (`---->`),
/// and may end in a cross or circle (`--x`, `--o`), which are drawn without a head.
private let _arrowRegex = _regex(
    #"^(<)?(-{2,}>|-\.+->|={2,}>|-{2,}[xo](?=\s)|-{3,}|-\.+-|={3,})(?:\s*\|([^|]*)\|)?"#
)

/// Matches a link with its label in the middle: `-- label -->`, `-. label .->`, `== label ==>`.
/// Group 1: optional `<` for bidirectional
/// Group 2: opening prefix (`--`, `-.`, `==`)
/// Group 3: label text
/// Group 4: closing arrow or line
private let _textEmbeddedArrowRegexes: [NSRegularExpression] = [
    _regex(#"^(<)?(--)\s*(.+?)\s*(-{2,}>|-{2,}[xo](?=\s)|-{3,})"#),
    _regex(#"^(<)?(-\.)\s*(.+?)\s*(-?\.+->?)"#),
    _regex(#"^(<)?(==)\s*(.+?)\s*(={2,}>|={3,})"#),
]

/// A hyphen or dot only belongs to an id when a word character follows it, so that
/// the link in `A-->B` is not read as part of the id.
private let _nodeId = #"^(\w+(?:[-.]\w+)*)"#
private let _bareNodeRegex = _regex(_nodeId)
private let _classShorthandRegex = _regex(#"^:::([\w][\w-]*)"#)

private let _nodePatterns: [(regex: NSRegularExpression, shape: ParsedNodeShape)] = [
    (_nodePattern(#"\(\(\("#, #"\)\)\)"#), .doublecircle),
    (_nodePattern(#"\(\["#, #"\]\)"#), .stadium),
    (_nodePattern(#"\(\("#, #"\)\)"#), .circle),
    (_nodePattern(#"\[\["#, #"\]\]"#), .subroutine),
    (_nodePattern(#"\[\("#, #"\)\]"#), .cylinder),
    (_nodePattern(#"\[\/"#, #"\\\]"#), .trapezoid),
    (_nodePattern(#"\[\\"#, #"\/\]"#), .trapezoidAlt),
    (_nodePattern(">", #"\]"#), .asymmetric),
    (_nodePattern(#"\{\{"#, #"\}\}"#), .hexagon),
    (_nodePattern(#"\["#, #"\]"#), .rectangle),
    (_nodePattern(#"\("#, #"\)"#), .rounded),
    (_nodePattern(#"\{"#, #"\}"#), .diamond),
]

/// A quoted label is tried first because it may contain the closing bracket.
private func _nodePattern(_ open: String, _ close: String) -> NSRegularExpression {
    _regex(_nodeId + open + #"("[^"]*"|.+?)"# + close)
}

public func parseMermaid(_ text: String) throws -> MermaidGraph {
    try _parseMermaidEntry(text)
}

private func _parseMermaidEntry(_ text: String) throws -> MermaidGraph {
    let lines = MermaidSource.statements(in: text)

    guard !lines.isEmpty else {
        throw FlowchartParserError.emptyDiagram
    }

    let header = lines[0]
    let parsed: ParsedGraph
    let diagramType: DiagramType

    if _regexTest(#"^stateDiagram(-v2)?\s*$"#, header, caseInsensitive: true) {
        parsed = try _parseStateDiagram(lines)
        diagramType = .stateDiagram
    } else {
        parsed = try _parseFlowchart(lines)
        diagramType = .flowchart
    }

    return MermaidGraph(type: diagramType, payload: parsed)
}

private func _parseFlowchart(_ lines: [String]) throws -> ParsedGraph {
    guard let header = lines.first else {
        throw FlowchartParserError.invalidHeader("")
    }

    guard let match = _regexGroups(#"^(?:graph|flowchart)(?:\s+(TD|TB|LR|BT|RL))?\s*$"#, header, caseInsensitive: true) else {
        throw FlowchartParserError.invalidHeader(header)
    }

    // Mermaid lays out top-down when the header names no direction.
    var graph = _WorkingGraph(direction: _parseDirection(match[safe: 1] ?? "") ?? .TD)
    var subgraphStack: [ParsedSubgraph] = []

    if lines.count <= 1 {
        return graph.toParsedGraph()
    }

    // Pre-scan: collect all subgraph IDs so forward-referenced subgraphs aren't
    // mistaken for bare nodes during edge parsing.
    for line in lines.dropFirst() {
        if let (id, _) = _parseSubgraphHeader(line) {
            graph.subgraphIds.insert(id)
        }
    }
    var openedSubgraphIds = Set<String>()

    for line in lines.dropFirst() {
        if let classDefMatch = _regexGroups(#"^classDef\s+(\w+)\s+(.+)$"#, line),
           let name = classDefMatch[safe: 1],
           let propsStr = classDefMatch[safe: 2]
        {
            graph.classDefs[name] = _parseStyleProps(propsStr)
            continue
        }

        if let classAssignMatch = _regexGroups(#"^class\s+([\w.,-]+)\s+(\w+)$"#, line),
           let idsRaw = classAssignMatch[safe: 1],
           let className = classAssignMatch[safe: 2]
        {
            for id in idsRaw.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where !id.isEmpty {
                graph.classAssignments[id] = className
            }
            continue
        }

        if let styleMatch = _regexGroups(#"^style\s+([\w.,-]+)\s+(.+)$"#, line),
           let idsRaw = styleMatch[safe: 1],
           let propsRaw = styleMatch[safe: 2]
        {
            let props = _parseStyleProps(propsRaw)
            for id in idsRaw.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where !id.isEmpty {
                graph.mergeNodeStyle(id, props)
            }
            continue
        }

        // --- linkStyle: `linkStyle 0 stroke:#f00` or `linkStyle default stroke:#f00` ---
        if let lsMatch = _regexGroups(#"^linkStyle\s+(default|[\d,\s]+)\s+(.+)$"#, line),
           let target = lsMatch[safe: 1],
           let propsRaw = lsMatch[safe: 2]
        {
            let props = _parseStyleProps(propsRaw)
            if target.trimmingCharacters(in: .whitespacesAndNewlines) == "default" {
                var merged = graph.linkStyles[-1] ?? [:]
                for (k, v) in props { merged[k] = v }
                graph.linkStyles[-1] = merged
            } else {
                for part in target.split(separator: ",") {
                    if let idx = Int(part.trimmingCharacters(in: .whitespacesAndNewlines)) {
                        var merged = graph.linkStyles[idx] ?? [:]
                        for (k, v) in props { merged[k] = v }
                        graph.linkStyles[idx] = merged
                    }
                }
            }
            continue
        }

        if let dirMatch = _regexGroups(#"^direction\s+(TD|TB|LR|BT|RL)\s*$"#, line, caseInsensitive: true),
           let dirToken = dirMatch[safe: 1],
           let dir = _parseDirection(dirToken),
           !subgraphStack.isEmpty
        {
            subgraphStack[subgraphStack.count - 1].direction = dir
            continue
        }

        if let (parsedId, label) = _parseSubgraphHeader(line) {
            // Titles can repeat, or have no word characters to build an id from. The layout
            // needs unique ids; `#` cannot occur in one the user wrote.
            var id = parsedId
            var suffix = 2
            while id.isEmpty || openedSubgraphIds.contains(id) {
                id = "\(parsedId)#\(suffix)"
                suffix += 1
            }
            openedSubgraphIds.insert(id)
            subgraphStack.append(ParsedSubgraph(id: id, label: label, nodeIds: [], children: [], direction: nil))
            continue
        }

        if line == "end" {
            graph.closeSubgraph(&subgraphStack)
            continue
        }

        _parseEdgeLine(line, graph: &graph, subgraphStack: &subgraphStack)
    }

    // A missing `end` should not make the group disappear.
    while !subgraphStack.isEmpty {
        graph.closeSubgraph(&subgraphStack)
    }

    return graph.toParsedGraph()
}

private func _parseSubgraphHeader(_ line: String) -> (id: String, label: String)? {
    guard let match = _regexGroups(#"^subgraph(?:\s+(.+))?$"#, line) else { return nil }
    let title = (match[safe: 1] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

    if let bracketMatch = _regexGroups(#"^([\w-]+)\s*\[(.+)\]$"#, title),
       let id = bracketMatch[safe: 1],
       let label = bracketMatch[safe: 2]
    {
        return (id, original_src_multiline_utils.normalizeBrTags(label))
    }

    let id = title
        .replacingOccurrences(of: #"\s+"#, with: "_", options: .regularExpression)
        .replacingOccurrences(of: #"[^\w]"#, with: "", options: .regularExpression)
    return (id, original_src_multiline_utils.normalizeBrTags(title))
}

private func _parseStateDiagram(_ lines: [String]) throws -> ParsedGraph {
    var graph = _WorkingGraph(direction: .TD)

    var compositeStack: [ParsedSubgraph] = []
    var composites: [String: ParsedSubgraph] = [:]
    var startCount = 0
    var endCount = 0

    if lines.count <= 1 {
        return graph.toParsedGraph()
    }

    // Pre-scan: a transition may name a composite state before it is declared.
    let compositeStateIds = Set(lines.dropFirst().compactMap { _parseCompositeHeader($0)?.id })

    for line in lines.dropFirst() {
        if let dirMatch = _regexGroups(#"^direction\s+(TD|TB|LR|BT|RL)\s*$"#, line, caseInsensitive: true),
           let dirToken = dirMatch[safe: 1],
           let direction = _parseDirection(dirToken)
        {
            if !compositeStack.isEmpty {
                compositeStack[compositeStack.count - 1].direction = direction
            } else {
                graph.direction = direction
            }
            continue
        }

        // --- linkStyle in state diagrams ---
        if let lsMatch = _regexGroups(#"^linkStyle\s+(default|[\d,\s]+)\s+(.+)$"#, line),
           let target = lsMatch[safe: 1],
           let propsRaw = lsMatch[safe: 2]
        {
            let props = _parseStyleProps(propsRaw)
            if target.trimmingCharacters(in: .whitespacesAndNewlines) == "default" {
                var merged = graph.linkStyles[-1] ?? [:]
                for (k, v) in props { merged[k] = v }
                graph.linkStyles[-1] = merged
            } else {
                let indices = target.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
                for idx in indices {
                    var merged = graph.linkStyles[idx] ?? [:]
                    for (k, v) in props { merged[k] = v }
                    graph.linkStyles[idx] = merged
                }
            }
            continue
        }

        if let (id, label) = _parseCompositeHeader(line) {
            if let existing = composites[id], !compositeStack.contains(where: { $0 === existing }) {
                // Declared again: carry on filling the same state.
                compositeStack.append(existing)
                continue
            }
            var uniqueId = id
            var suffix = 2
            while composites[uniqueId] != nil {
                uniqueId = "\(id)#\(suffix)"
                suffix += 1
            }
            let composite = ParsedSubgraph(id: uniqueId, label: label, nodeIds: [], children: [], direction: nil)
            composites[uniqueId] = composite
            compositeStack.append(composite)
            continue
        }

        if line == "}" {
            graph.closeSubgraph(&compositeStack)
            continue
        }

        if let aliasMatch = _regexGroups(#"^state\s+\"([^\"]+)\"\s+as\s+([\w\p{L}-]+)\s*$"#, line),
           let labelRaw = aliasMatch[safe: 1],
           let id = aliasMatch[safe: 2]
        {
            _describeState(&graph, &compositeStack, composites, compositeStateIds, id: id, label: labelRaw)
            continue
        }

        if let transitionMatch = _regexGroups(#"^(\[\*\]|[\w\p{L}-]+)\s*(-->)\s*(\[\*\]|[\w\p{L}-]+)(?:\s*:\s*(.+))?$"#, line),
           let sourceRaw = transitionMatch[safe: 1],
           let targetRaw = transitionMatch[safe: 3]
        {
            var sourceId = sourceRaw
            var targetId = targetRaw
            let rawLabel = transitionMatch[safe: 4]?.trimmingCharacters(in: .whitespacesAndNewlines)
            let edgeLabel = (rawLabel?.isEmpty == false) ? original_src_multiline_utils.normalizeBrTags(rawLabel!) : nil

            if sourceId == "[*]" {
                startCount += 1
                sourceId = startCount > 1 ? "_start\(startCount)" : "_start"
                _registerStateNode(&graph, &compositeStack, ParsedNode(id: sourceId, label: "", shape: .stateStart))
            } else if !compositeStateIds.contains(sourceId) {
                _ensureStateNode(&graph, &compositeStack, sourceId)
            }

            if targetId == "[*]" {
                endCount += 1
                targetId = endCount > 1 ? "_end\(endCount)" : "_end"
                _registerStateNode(&graph, &compositeStack, ParsedNode(id: targetId, label: "", shape: .stateEnd))
            } else if !compositeStateIds.contains(targetId) {
                _ensureStateNode(&graph, &compositeStack, targetId)
            }

            graph.edges.append(
                ParsedEdge(
                    source: sourceId,
                    target: targetId,
                    label: edgeLabel,
                    style: .solid,
                    hasArrowStart: false,
                    hasArrowEnd: true
                )
            )
            continue
        }

        if let descMatch = _regexGroups(#"^([\w\p{L}-]+)\s*:\s*(.+)$"#, line),
           let id = descMatch[safe: 1],
           let labelRaw = descMatch[safe: 2]
        {
            _describeState(&graph, &compositeStack, composites, compositeStateIds, id: id, label: labelRaw)
            continue
        }
    }

    while !compositeStack.isEmpty {
        graph.closeSubgraph(&compositeStack)
    }

    return graph.toParsedGraph()
}

private func _parseCompositeHeader(_ line: String) -> (id: String, label: String)? {
    guard let match = _regexGroups(#"^state\s+(?:\"([^\"]+)\"\s+as\s+)?([\w\p{L}-]+)\s*\{$"#, line),
          let id = match[safe: 2]
    else {
        return nil
    }
    let label = match[safe: 1] ?? ""
    return (id, label.isEmpty ? id : original_src_multiline_utils.normalizeBrTags(label))
}

private func _describeState(
    _ graph: inout _WorkingGraph,
    _ stack: inout [ParsedSubgraph],
    _ composites: [String: ParsedSubgraph],
    _ compositeIds: Set<String>,
    id: String,
    label: String
) {
    let label = original_src_multiline_utils.normalizeBrTags(label.trimmingCharacters(in: .whitespacesAndNewlines))
    guard !compositeIds.contains(id) else {
        composites[id]?.label = label
        return
    }
    _registerStateNode(&graph, &stack, ParsedNode(id: id, label: label, shape: .rounded))
}

/// Registers a state, replacing the placeholder a transition may have created for it earlier.
private func _registerStateNode(_ graph: inout _WorkingGraph, _ compositeStack: inout [ParsedSubgraph], _ node: ParsedNode) {
    graph.upsertNode(node)
    _trackInSubgraph(&compositeStack, node.id)
}

private func _ensureStateNode(_ graph: inout _WorkingGraph, _ compositeStack: inout [ParsedSubgraph], _ id: String) {
    if graph.nodesById[id] == nil {
        graph.upsertNode(ParsedNode(id: id, label: id, shape: .rounded))
    }
    _trackInSubgraph(&compositeStack, id)
}

private func _parseStyleProps(_ propsStr: String) -> [String: String] {
    // Strip trailing semicolons — Mermaid tolerates them (e.g. `stroke:#f00;`)
    let cleaned = propsStr.replacingOccurrences(of: #";[\s]*$"#, with: "", options: .regularExpression)
    var props: [String: String] = [:]
    for item in _splitAtTopLevelCommas(cleaned) {
        guard let idx = item.firstIndex(of: ":") else { continue }
        let key = item[..<idx].trimmingCharacters(in: .whitespacesAndNewlines)
        let value = item[item.index(after: idx)...].trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty, !value.isEmpty {
            props[key] = value
        }
    }
    return props
}

/// Splits at commas, except those between parentheses, as in `rgb(255, 0, 0)`.
private func _splitAtTopLevelCommas(_ text: String) -> [String] {
    var parts = [""]
    var depth = 0
    for character in text {
        if character == ",", depth == 0 {
            parts.append("")
            continue
        }
        if character == "(" { depth += 1 }
        if character == ")" { depth = max(0, depth - 1) }
        parts[parts.count - 1].append(character)
    }
    return parts
}

private func _parseEdgeLine(_ line: String, graph: inout _WorkingGraph, subgraphStack: inout [ParsedSubgraph]) {
    var remaining = line.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let firstGroup = _consumeNodeGroup(remaining, graph: &graph, subgraphStack: &subgraphStack), !firstGroup.ids.isEmpty else {
        return
    }

    remaining = firstGroup.remaining.trimmingCharacters(in: .whitespacesAndNewlines)
    var prevGroupIds = firstGroup.ids

    while !remaining.isEmpty {
        var hasArrowStart = false
        var edgeLabel: String?
        var style: ParsedEdgeStyle
        var hasArrowEnd: Bool

        if let arrowMatch = _regexMatch(_arrowRegex, remaining),
           let full = arrowMatch[safe: 0],
           let op = arrowMatch[safe: 2]
        {
            hasArrowStart = !(arrowMatch[safe: 1] ?? "").isEmpty
            let rawLabel = arrowMatch[safe: 3]?.trimmingCharacters(in: .whitespacesAndNewlines)
            edgeLabel = (rawLabel?.isEmpty == false) ? original_src_multiline_utils.normalizeBrTags(rawLabel!) : nil
            remaining = String(remaining.dropFirst(full.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            style = _linkStyle(op)
            hasArrowEnd = op.hasSuffix(">")
        } else if let teMatch = _textEmbeddedArrowRegexes.lazy.compactMap({ _regexMatch($0, remaining) }).first,
                  let full = teMatch[safe: 0],
                  let labelText = teMatch[safe: 3],
                  let closeOp = teMatch[safe: 4]
        {
            // Fallback: text-embedded label syntax (-- Yes -->, -. Maybe .->, == Sure ==>)
            hasArrowStart = !(teMatch[safe: 1] ?? "").isEmpty
            let trimmedLabel = labelText.trimmingCharacters(in: .whitespacesAndNewlines)
            edgeLabel = trimmedLabel.isEmpty ? nil : original_src_multiline_utils.normalizeBrTags(trimmedLabel)
            remaining = String(remaining.dropFirst(full.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            style = _linkStyle(closeOp)
            hasArrowEnd = closeOp.hasSuffix(">")
        } else {
            break
        }

        guard let nextGroup = _consumeNodeGroup(remaining, graph: &graph, subgraphStack: &subgraphStack), !nextGroup.ids.isEmpty else {
            break
        }

        remaining = nextGroup.remaining.trimmingCharacters(in: .whitespacesAndNewlines)

        for sourceId in prevGroupIds {
            for targetId in nextGroup.ids {
                graph.edges.append(
                    ParsedEdge(
                        source: sourceId,
                        target: targetId,
                        label: edgeLabel,
                        style: style,
                        hasArrowStart: hasArrowStart,
                        hasArrowEnd: hasArrowEnd
                    )
                )
            }
        }

        prevGroupIds = nextGroup.ids
    }
}

private func _consumeNodeGroup(_ text: String, graph: inout _WorkingGraph, subgraphStack: inout [ParsedSubgraph]) -> _ConsumedNodeGroup? {
    guard let first = _consumeNode(text, graph: &graph, subgraphStack: &subgraphStack) else {
        return nil
    }

    var ids: [String] = [first.id]
    var remaining = first.remaining.trimmingCharacters(in: .whitespacesAndNewlines)

    while remaining.hasPrefix("&") {
        remaining = String(remaining.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let next = _consumeNode(remaining, graph: &graph, subgraphStack: &subgraphStack) else {
            break
        }
        ids.append(next.id)
        remaining = next.remaining.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    return _ConsumedNodeGroup(ids: ids, remaining: remaining)
}

private func _consumeNode(_ text: String, graph: inout _WorkingGraph, subgraphStack: inout [ParsedSubgraph]) -> _ConsumedNode? {
    var id: String?
    var remaining = text

    for pattern in _nodePatterns {
        guard let match = _regexMatch(pattern.regex, text),
              let full = match[safe: 0],
              let matchedId = match[safe: 1],
              let rawLabel = match[safe: 2]
        else {
            continue
        }

        // `A[Label]` where A is a subgraph refers to the subgraph; a node with the same id
        // would make every edge to it ambiguous.
        if !graph.subgraphIds.contains(matchedId) {
            let label = original_src_multiline_utils.normalizeBrTags(rawLabel)
            graph.upsertNode(ParsedNode(id: matchedId, label: label, shape: pattern.shape))
            _trackInSubgraph(&subgraphStack, matchedId)
        }
        id = matchedId
        remaining = String(text.dropFirst(full.count))
        break
    }

    if id == nil,
       let bare = _regexMatch(_bareNodeRegex, text),
       let full = bare[safe: 0],
       let bareId = bare[safe: 1]
    {
        id = bareId
        if !graph.subgraphIds.contains(bareId) {
            if graph.nodesById[bareId] == nil {
                graph.upsertNode(ParsedNode(id: bareId, label: bareId, shape: .rectangle))
            }
            _trackInSubgraph(&subgraphStack, bareId)
        }
        remaining = String(text.dropFirst(full.count))
    }

    guard let nodeId = id else {
        return nil
    }

    if let classMatch = _regexMatch(_classShorthandRegex, remaining),
       let full = classMatch[safe: 0],
       let className = classMatch[safe: 1]
    {
        graph.classAssignments[nodeId] = className
        remaining = String(remaining.dropFirst(full.count))
    }

    return _ConsumedNode(id: nodeId, remaining: remaining)
}

private func _trackInSubgraph(_ subgraphStack: inout [ParsedSubgraph], _ nodeId: String) {
    if !subgraphStack.isEmpty {
        let current = subgraphStack[subgraphStack.count - 1]
        if !current.nodeIds.contains(nodeId) {
            current.nodeIds.append(nodeId)
        }
    }
}

private func _linkStyle(_ op: String) -> ParsedEdgeStyle {
    if op.contains(".") { return .dotted }
    if op.contains("=") { return .thick }
    return .solid
}

private func _parseDirection(_ token: String) -> ParsedDirection? {
    ParsedDirection(rawValue: token.uppercased())
}

private func _regexTest(_ pattern: String, _ input: String, caseInsensitive: Bool = false) -> Bool {
    _regexGroups(pattern, input, caseInsensitive: caseInsensitive) != nil
}

private func _regexGroups(_ pattern: String, _ input: String, caseInsensitive: Bool = false) -> [String]? {
    let options: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
    guard let regex = try? NSRegularExpression(pattern: pattern, options: options),
          let match = regex.firstMatch(in: input, options: [], range: NSRange(input.startIndex..., in: input))
    else {
        return nil
    }

    var groups: [String] = []
    for i in 0..<match.numberOfRanges {
        let nsRange = match.range(at: i)
        if nsRange.location == NSNotFound {
            groups.append("")
            continue
        }
        if let range = Range(nsRange, in: input) {
            groups.append(String(input[range]))
        } else {
            groups.append("")
        }
    }
    return groups
}

private func _regexMatch(_ regex: NSRegularExpression, _ input: String) -> [String]? {
    guard let match = regex.firstMatch(in: input, options: [], range: NSRange(input.startIndex..., in: input)) else {
        return nil
    }

    var groups: [String] = []
    for i in 0..<match.numberOfRanges {
        let nsRange = match.range(at: i)
        if nsRange.location == NSNotFound {
            groups.append("")
            continue
        }
        if let range = Range(nsRange, in: input) {
            groups.append(String(input[range]))
        } else {
            groups.append("")
        }
    }
    return groups
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

open class original_src_parser {
    public init() {}

    // Marker to keep transpiled outputs linked to elk-swift runtime.
    public static let __elkVersion = ElkSwift.version

    // Export inventory from TypeScript source:
    // - export function parseMermaid
    public static func parseMermaid(_ text: String) throws -> MermaidGraph {
        try _parseMermaidEntry(text)
    }
}
