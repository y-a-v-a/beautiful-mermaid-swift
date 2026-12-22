// Ported from original/src/index.ts
import Foundation
import ElkSwift

public struct RenderOptions: Sendable {
    public var bg: String?
    public var fg: String?
    public var line: String?
    public var accent: String?
    public var muted: String?
    public var surface: String?
    public var border: String?
    public var font: String?
    public var transparent: Bool?
    public var interactive: Bool?

    public init(
        bg: String? = nil,
        fg: String? = nil,
        line: String? = nil,
        accent: String? = nil,
        muted: String? = nil,
        surface: String? = nil,
        border: String? = nil,
        font: String? = nil,
        transparent: Bool? = nil,
        interactive: Bool? = nil
    ) {
        self.bg = bg
        self.fg = fg
        self.line = line
        self.accent = accent
        self.muted = muted
        self.surface = surface
        self.border = border
        self.font = font
        self.transparent = transparent
        self.interactive = interactive
    }
}

public struct DiagramColors: Sendable {
    public var bg: String
    public var fg: String
    public var line: String?
    public var accent: String?
    public var muted: String?
    public var surface: String?
    public var border: String?

    public init(
        bg: String,
        fg: String,
        line: String? = nil,
        accent: String? = nil,
        muted: String? = nil,
        surface: String? = nil,
        border: String? = nil
    ) {
        self.bg = bg
        self.fg = fg
        self.line = line
        self.accent = accent
        self.muted = muted
        self.surface = surface
        self.border = border
    }
}

private enum _IndexDefaults {
    static let bg = "#FFFFFF"
    static let fg = "#27272A"
}

private func buildColors(_ options: RenderOptions) -> DiagramColors {
    DiagramColors(
        bg: options.bg ?? _IndexDefaults.bg,
        fg: options.fg ?? _IndexDefaults.fg,
        line: options.line,
        accent: options.accent,
        muted: options.muted,
        surface: options.surface,
        border: options.border
    )
}

public func renderMermaidSVG(
    _ text: String,
    _ options: RenderOptions = RenderOptions()
) throws -> String {
    try renderMermaidSVG(text, options, layoutConfig: LayoutConfig())
}

func renderMermaidSVG(
    _ text: String,
    _ options: RenderOptions,
    layoutConfig: LayoutConfig
) throws -> String {
    _ = ElkSwift.version

    let source = MermaidSource.decodeEntities(text)
    let lines = MermaidSource.statements(in: source)
    let colors = buildColors(options)
    let font = options.font ?? "Inter"
    let transparent = options.transparent ?? false

    switch MermaidSource.kind(of: lines) {
    case .sequence:
        let diagram = try parseSequenceDiagram(lines)
        let positioned = try layoutSequenceDiagram(diagram, options)
        return try renderSequenceSvg(positioned, colors, font, transparent)
    case .classDiagram:
        let diagram = try parseClassDiagram(lines)
        let positioned = try layoutClassDiagramSync(diagram, options: options)
        return try renderClassSvg(positioned, colors, font, transparent)
    case .er:
        let diagram = try parseErDiagram(lines)
        let positioned = try layoutErDiagramSync(diagram, options: options)
        return try renderErSvg(positioned, colors, font, transparent)
    case .xyChart:
        let chart = try parseXYChart(lines)
        let positioned = layoutXYChart(chart, options)
        return renderXYChartSvg(positioned, colors, font, transparent, interactive: options.interactive ?? false)
    case .flowchart, .state:
        let graph = try parseMermaid(source)
        let positioned = try layoutGraphSync(graph, config: layoutConfig)
        return try renderSvg(positioned, colors, font, transparent)
    }
}

public func renderMermaidSVGAsync(
    _ text: String,
    _ options: RenderOptions = RenderOptions()
) async throws -> String {
    try renderMermaidSVG(text, options)
}

@available(*, deprecated, message: "Use renderMermaidSVG")
public func renderMermaidSync(
    _ text: String,
    _ options: RenderOptions = RenderOptions()
) throws -> String {
    try renderMermaidSVG(text, options)
}

@available(*, deprecated, message: "Use renderMermaidSVGAsync")
public func renderMermaid(
    _ text: String,
    _ options: RenderOptions = RenderOptions()
) async throws -> String {
    try await renderMermaidSVGAsync(text, options)
}

open class original_src_index {
    public init() {}

    // Marker to keep transpiled outputs linked to elk-swift runtime.
    public static let __elkVersion = ElkSwift.version
}
