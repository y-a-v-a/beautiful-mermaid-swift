import Foundation
import CoreGraphics
import CoreText

#if targetEnvironment(macCatalyst)
import UIKit
#elseif canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public enum TextAlignment {
    case left
    case center
    case right
}

public enum VerticalAlignment {
    case top
    case center
    case bottom
}

public class LabelRenderer {

    /// Height of a line of text, relative to the font size. The SVG renderer uses the same value.
    static let lineHeightRatio: CGFloat = 1.3

    public init() {}

    public func drawText(
        _ text: String,
        at point: CGPoint,
        context: CGContext,
        color: BMColor,
        font: BMFont,
        alignment: TextAlignment = .center
    ) {
        guard !text.isEmpty else { return }

        let line = attributedLine(text, font: font, color: color)
        let size = line.size()
        let origin = CGPoint(
            x: originX(of: size.width, at: point.x, alignment: alignment),
            y: point.y - size.height / 2
        )
        drawAttributedString(line, in: CGRect(origin: origin, size: size), context: context)
    }

    public func drawText(
        _ text: String,
        in rect: CGRect,
        context: CGContext,
        color: BMColor,
        font: BMFont,
        alignment: TextAlignment = .left,
        verticalAlignment: VerticalAlignment = .center
    ) {
        guard !text.isEmpty else { return }

        let line = attributedLine(text, font: font, color: color)
        let size = line.size()
        let y: CGFloat
        switch verticalAlignment {
        case .top: y = rect.minY
        case .center: y = rect.midY - size.height / 2
        case .bottom: y = rect.maxY - size.height
        }

        let origin = CGPoint(x: originX(of: size.width, in: rect, alignment: alignment), y: y)
        drawAttributedString(line, in: CGRect(origin: origin, size: size), context: context)
    }

    /// Draw multiline text (newline-separated) with each line individually positioned,
    /// matching the TS renderMultilineText vertical centering formula.
    /// Lines are centered on `rect.midY` using `lineHeight = fontSize * 1.3`.
    public func drawMultilineText(
        _ text: String,
        in rect: CGRect,
        context: CGContext,
        color: BMColor,
        font: BMFont,
        alignment: TextAlignment = .center,
        lineSpacing: CGFloat = 4
    ) {
        guard !text.isEmpty else { return }

        let lines = text.components(separatedBy: "\n")
        let lineHeight = font.pointSize * Self.lineHeightRatio
        let firstCenterY = rect.midY - CGFloat(lines.count - 1) / 2 * lineHeight

        for (index, text) in lines.enumerated() where !text.isEmpty {
            let line = attributedLine(text, font: font, color: color)
            let size = line.size()
            let origin = CGPoint(
                x: originX(of: size.width, in: rect, alignment: alignment),
                y: firstCenterY + CGFloat(index) * lineHeight - size.height / 2
            )
            drawAttributedString(line, in: CGRect(origin: origin, size: size), context: context)
        }
    }

    // MARK: - Text Measurement

    /// The size of a label as it is drawn: without its formatting tags, one line per newline.
    public func measureText(_ text: String, font: BMFont) -> CGSize {
        let sizes = text.components(separatedBy: "\n").map { attributedLine($0, font: font).size() }
        let width = sizes.map(\.width).max() ?? 0
        guard sizes.count > 1 else { return CGSize(width: width, height: sizes.first?.height ?? 0) }
        return CGSize(width: width, height: CGFloat(sizes.count) * font.pointSize * Self.lineHeightRatio)
    }

    // MARK: - Private

    private func originX(of width: CGFloat, at x: CGFloat, alignment: TextAlignment) -> CGFloat {
        switch alignment {
        case .left: return x
        case .center: return x - width / 2
        case .right: return x - width
        }
    }

    private func originX(of width: CGFloat, in rect: CGRect, alignment: TextAlignment) -> CGFloat {
        switch alignment {
        case .left: return rect.minX
        case .center: return rect.midX - width / 2
        case .right: return rect.maxX - width
        }
    }

    /// One line of a label, with its `<b>`, `<i>`, `<u>` and `<s>` tags turned into attributes.
    private func attributedLine(_ text: String, font: BMFont, color: BMColor? = nil) -> NSAttributedString {
        let line = NSMutableAttributedString()
        for segment in original_src_multiline_utils.parseInlineFormatting(text) {
            var attributes: [NSAttributedString.Key: Any] = [
                .font: styledFont(font, bold: segment.bold, italic: segment.italic)
            ]
            attributes[.foregroundColor] = color
            if segment.underline {
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            if segment.strikethrough {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            line.append(NSAttributedString(string: segment.text, attributes: attributes))
        }
        return line
    }

    private func styledFont(_ font: BMFont, bold: Bool, italic: Bool) -> BMFont {
        var result = font
        if bold {
            // The names of system fonts start with a dot. They have a font for every weight, and adding
            // the bold trait can leave one that already has a weight as it is.
            result = font.fontName.hasPrefix(".") ? boldSystemFont(like: font) : addingTrait(.bold, to: font)
        }
        if italic {
            result = addingTrait(.italic, to: result)
        }
        return result
    }

    private enum FontTrait {
        case bold
        case italic
    }

    #if targetEnvironment(macCatalyst) || canImport(UIKit)
    private func boldSystemFont(like font: BMFont) -> BMFont {
        font.fontDescriptor.symbolicTraits.contains(.traitMonoSpace)
            ? .monospacedSystemFont(ofSize: font.pointSize, weight: .bold)
            : .systemFont(ofSize: font.pointSize, weight: .bold)
    }

    private func addingTrait(_ trait: FontTrait, to font: BMFont) -> BMFont {
        var traits = font.fontDescriptor.symbolicTraits
        traits.insert(trait == .bold ? .traitBold : .traitItalic)
        return font.fontDescriptor.withSymbolicTraits(traits)
            .map { UIFont(descriptor: $0, size: font.pointSize) } ?? font
    }
    #elseif canImport(AppKit)
    private func boldSystemFont(like font: BMFont) -> BMFont {
        font.isFixedPitch
            ? .monospacedSystemFont(ofSize: font.pointSize, weight: .bold)
            : .systemFont(ofSize: font.pointSize, weight: .bold)
    }

    private func addingTrait(_ trait: FontTrait, to font: BMFont) -> BMFont {
        NSFontManager.shared.convert(font, toHaveTrait: trait == .bold ? .boldFontMask : .italicFontMask)
    }
    #endif

    /// Draws into the given context, which has its origin at the top left. UIKit and AppKit draw text
    /// into their current context, so it is made current for as long as this takes.
    private func drawAttributedString(
        _ attributedString: NSAttributedString,
        in rect: CGRect,
        context: CGContext
    ) {
        context.saveGState()
        defer { context.restoreGState() }

        #if targetEnvironment(macCatalyst) || canImport(UIKit)
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        attributedString.draw(in: rect)
        #elseif canImport(AppKit)
        // Unflip around the center of the text, for a context that is not marked as flipped.
        context.translateBy(x: 0, y: rect.midY)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: 0, y: -rect.midY)

        let previous = NSGraphicsContext.current
        defer { NSGraphicsContext.current = previous }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        attributedString.draw(in: rect)
        #endif
    }
}
