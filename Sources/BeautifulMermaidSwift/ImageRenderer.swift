import Foundation
import CoreGraphics
#if targetEnvironment(macCatalyst)
import UIKit
#elseif canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public final class MermaidImageRenderer {
    public var theme: DiagramTheme
    public var layoutConfig: LayoutConfig
    public var scale: CGFloat = 2.0

    public init(theme: DiagramTheme = .default, config: LayoutConfig = LayoutConfig()) {
        self.theme = theme
        self.layoutConfig = config
    }

    /// Prepare a diagram for direct CGContext rendering.
    public func prepare(from source: String) throws -> PreparedDiagram? {
        try _prepare(from: source)
    }

    func _prepare(from source: String) throws -> PreparedDiagram {
        let graph = try MermaidParser.parse(source)
        let layout = GraphLayout(config: layoutConfig)
        let positioned = try layout.layout(graph)
        let renderer = DiagramRenderer(theme: theme)

        let bounds = CGRect(x: 0, y: 0, width: max(1, positioned.width), height: max(1, positioned.height))
        return PreparedDiagram(bounds: bounds) { context, renderBounds in
            renderer.render(positioned, in: context, bounds: renderBounds)
        }
    }

    /// Render a Mermaid diagram to an image using the CGContext pipeline.
    public func renderImage(from source: String, scale overrideScale: CGFloat? = nil) throws -> BMImage? {
        guard let prepared = try prepare(from: source) else { return nil }
        return _renderPrepared(prepared, scale: overrideScale ?? scale)
    }

    /// Render a positioned graph to an image.
    public func renderImage(from positioned: PositionedGraph, scale overrideScale: CGFloat? = nil) -> BMImage? {
        let renderer = DiagramRenderer(theme: theme)
        let bounds = CGRect(x: 0, y: 0, width: max(1, positioned.width), height: max(1, positioned.height))
        let prepared = PreparedDiagram(bounds: bounds) { context, renderBounds in
            renderer.render(positioned, in: context, bounds: renderBounds)
        }
        return _renderPrepared(prepared, scale: overrideScale ?? scale)
    }

    /// Render with custom output size (diagram will be aspect-fit scaled).
    ///
    /// The size is in points, and `scale` sets the number of pixels per point.
    public func renderImage(from source: String, size: CGSize) throws -> BMImage? {
        guard let prepared = try prepare(from: source) else { return nil }
        return _renderPreparedFitted(prepared, size: size)
    }

    /// Render via SVG path (fallback for cases where SVG string output is needed).
    public func renderSVG(from source: String) throws -> String {
        _ = _ElkBridge.version
        let options = RenderOptions(
            bg: _hex(theme.background),
            fg: _hex(theme.foreground),
            line: _hex(theme.effectiveLine()),
            accent: _hex(theme.effectiveAccent()),
            muted: _hex(theme.effectiveMuted()),
            surface: _hex(theme.effectiveSurface()),
            border: _hex(theme.effectiveBorder()),
            transparent: theme.transparent
        )

        return StaticSVG.resolve(try renderMermaidSVG(source, options, layoutConfig: layoutConfig))
    }

    /// Render via SVG path to an image (legacy behavior).
    public func renderSVGImage(from source: String) throws -> BMImage? {
        let svg = try renderSVG(from: source)
        guard let data = svg.data(using: .utf8) else { return nil }
        #if targetEnvironment(macCatalyst)
        return UIImage(data: data)
        #elseif canImport(AppKit)
        return NSImage(data: data)
        #elseif canImport(UIKit)
        return UIImage(data: data)
        #else
        return nil
        #endif
    }

    #if targetEnvironment(macCatalyst) || canImport(UIKit)
    public func renderPNG(from source: String) throws -> Data? {
        guard let image = try renderImage(from: source) else { return nil }
        return image.pngData()
    }

    public func renderJPEG(from source: String, quality: CGFloat = 0.9) throws -> Data? {
        guard let image = try renderImage(from: source) else { return nil }
        return image.jpegData(compressionQuality: quality)
    }
    #elseif canImport(AppKit)
    public func renderPNG(from source: String) throws -> Data? {
        guard let image = try renderImage(from: source),
              let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData) else { return nil }
        return bitmap.representation(using: .png, properties: [:])
    }

    public func renderJPEG(from source: String, quality: CGFloat = 0.9) throws -> Data? {
        guard let image = try renderImage(from: source),
              let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData) else { return nil }
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: quality])
    }
    #endif

    // MARK: - Private

    private func _renderPrepared(_ prepared: PreparedDiagram, scale: CGFloat) -> BMImage? {
        _renderBitmap(size: prepared.bounds.size, scale: scale) { context in
            context.translateBy(x: -prepared.bounds.minX, y: -prepared.bounds.minY)
            prepared.render(context, prepared.bounds)
        }
    }

    private func _renderPreparedFitted(_ prepared: PreparedDiagram, size: CGSize) -> BMImage? {
        let bounds = prepared.bounds
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let fitScale = min(size.width / bounds.width, size.height / bounds.height)

        return _renderBitmap(size: size, scale: scale) { context in
            context.translateBy(
                x: (size.width - bounds.width * fitScale) / 2,
                y: (size.height - bounds.height * fitScale) / 2
            )
            context.scaleBy(x: fitScale, y: fitScale)
            context.translateBy(x: -bounds.minX, y: -bounds.minY)
            prepared.render(context, bounds)
        }
    }

    /// Draws into a new image. The context has its origin at the top left on every platform.
    private func _renderBitmap(
        size: CGSize,
        scale: CGFloat,
        draw: (CGContext) -> Void
    ) -> BMImage? {
        let pixelWidth = (size.width * scale).rounded(.up)
        let pixelHeight = (size.height * scale).rounded(.up)
        // Also false for NaN and infinity, which cannot be converted to `Int`.
        guard (1..<CGFloat(Int32.max)).contains(pixelWidth),
              (1..<CGFloat(Int32.max)).contains(pixelHeight) else { return nil }
        // Includes the pixels that the size covers only in part.
        let canvas = CGRect(x: 0, y: 0, width: pixelWidth / scale, height: pixelHeight / scale)

        #if targetEnvironment(macCatalyst) || canImport(UIKit)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale

        return UIGraphicsImageRenderer(size: size, format: format).image { rendererContext in
            let context = rendererContext.cgContext
            _fillBackground(of: context, in: canvas)
            draw(context)
        }
        #elseif canImport(AppKit)
        guard let context = CGContext(
            data: nil, width: Int(pixelWidth), height: Int(pixelHeight),
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else { return nil }

        // A bitmap context has its origin at the bottom left.
        context.translateBy(x: 0, y: pixelHeight)
        context.scaleBy(x: scale, y: -scale)
        _fillBackground(of: context, in: canvas)
        draw(context)

        guard let cgImage = context.makeImage() else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        bitmap.size = size
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        return image
        #endif
    }

    private func _fillBackground(of context: CGContext, in rect: CGRect) {
        guard !theme.transparent else { return }
        context.setFillColor(theme.background.cgColor)
        context.fill(rect)
    }
}

// MARK: - Convenience API

extension MermaidImageRenderer {
    public static func render(
        _ source: String,
        theme: DiagramTheme = .default,
        scale: CGFloat = 2.0
    ) throws -> BMImage? {
        let renderer = MermaidImageRenderer(theme: theme)
        renderer.scale = scale
        return try renderer.renderImage(from: source)
    }

    public static func render(
        _ source: String,
        size: CGSize,
        theme: DiagramTheme = .default
    ) throws -> BMImage? {
        let renderer = MermaidImageRenderer(theme: theme)
        return try renderer.renderImage(from: source, size: size)
    }
}
