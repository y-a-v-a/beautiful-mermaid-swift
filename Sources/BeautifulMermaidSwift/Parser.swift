import Foundation
import ElkSwift

internal enum _ElkBridge {
    // Keeps explicit linkage to ElkSwift runtime.
    static var version: String { ElkSwift.version }
}

public enum MermaidParser {
    public static func parse(_ source: String) throws -> MermaidGraph {
        _ = _ElkBridge.version
        let decoded = MermaidSource.decodeEntities(source)
        let lines = MermaidSource.statements(in: decoded)

        switch MermaidSource.kind(of: lines) {
        case .sequence:
            return MermaidGraph(type: .sequenceDiagram, payload: try parseSequenceDiagram(lines))
        case .classDiagram:
            return MermaidGraph(type: .classDiagram, payload: try parseClassDiagram(lines))
        case .er:
            return MermaidGraph(type: .erDiagram, payload: try parseErDiagram(lines))
        case .xyChart:
            return MermaidGraph(type: .xyChart, payload: try parseXYChart(lines))
        case .flowchart, .state:
            return try parseMermaid(decoded)
        }
    }
}
