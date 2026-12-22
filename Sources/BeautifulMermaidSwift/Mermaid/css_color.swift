import Foundation

/// A color as written in a Mermaid `style`, `classDef` or `linkStyle` statement, or in rendered SVG.
struct CSSColor: Equatable {
    /// Components from 0 to 1, not premultiplied.
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    static let transparent = CSSColor(red: 0, green: 0, blue: 0, alpha: 0)

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// Accepts hexadecimal colors of 3, 4, 6 or 8 digits, with or without `#`, `rgb()`, `rgba()`,
    /// the named colors, `transparent` and `none`. Returns `nil` for anything else.
    init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text == "none" || text == "transparent" {
            self = .transparent
        } else if let hex = Self.named[text] {
            self.init(hex: hex)
        } else if text.hasPrefix("rgb") {
            self.init(function: text)
        } else {
            self.init(hex: text.hasPrefix("#") ? text.dropFirst() : text[...])
        }
    }

    private init?(hex: Substring) {
        guard hex.allSatisfy(\.isHexDigit), hex.allSatisfy(\.isASCII) else { return nil }
        let isShort = hex.count == 3 || hex.count == 4
        guard isShort || hex.count == 6 || hex.count == 8 else { return nil }

        let digits = hex.compactMap(\.hexDigitValue)
        let components = isShort
            ? digits.map { Double($0 * 17) / 255 }
            : stride(from: 0, to: digits.count, by: 2).map { Double(digits[$0] * 16 + digits[$0 + 1]) / 255 }
        self.init(
            red: components[0],
            green: components[1],
            blue: components[2],
            alpha: components.count > 3 ? components[3] : 1
        )
    }

    private init?(function text: String) {
        guard let open = text.firstIndex(of: "("), text.hasSuffix(")"),
              ["rgb", "rgba"].contains(text[..<open]) else { return nil }
        let arguments = text[text.index(after: open)...].dropLast()
            .split { $0 == "," || $0 == "/" || $0.isWhitespace }
        guard arguments.count == 3 || arguments.count == 4 else { return nil }

        var components: [Double] = []
        for (index, argument) in arguments.enumerated() {
            let isPercentage = argument.hasSuffix("%")
            guard let number = Double(isPercentage ? argument.dropLast() : argument), number.isFinite else {
                return nil
            }
            let maximum: Double = isPercentage ? 100 : (index == 3 ? 1 : 255)
            components.append(min(1, max(0, number / maximum)))
        }
        self.init(
            red: components[0],
            green: components[1],
            blue: components[2],
            alpha: components.count > 3 ? components[3] : 1
        )
    }

    /// Opaque colors as `#RRGGBB`, others as `rgba()`.
    var cssText: String {
        let bytes = [red, green, blue].map { Int((min(1, max(0, $0)) * 255).rounded()) }
        if alpha >= 1 {
            return String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
        }
        let shortAlpha = (alpha * 1000).rounded() / 1000
        return "rgba(\(bytes[0]), \(bytes[1]), \(bytes[2]), \(shortAlpha))"
    }

    /// `color-mix(in srgb, first weight, second)`: the components are weighted by alpha.
    static func mix(_ first: CSSColor, _ second: CSSColor, firstWeight weight: Double) -> CSSColor {
        let alpha = first.alpha * weight + second.alpha * (1 - weight)
        guard alpha > 0 else { return .transparent }
        func component(_ path: KeyPath<CSSColor, Double>) -> Double {
            (first[keyPath: path] * first.alpha * weight
                + second[keyPath: path] * second.alpha * (1 - weight)) / alpha
        }
        return CSSColor(red: component(\.red), green: component(\.green), blue: component(\.blue), alpha: alpha)
    }

    private static let named: [String: Substring] = {
        var colors: [String: Substring] = [:]
        for entry in namedColors.split(whereSeparator: \.isWhitespace) {
            let parts = entry.split(separator: ":")
            colors[String(parts[0])] = parts[1]
        }
        return colors
    }()

    private static let namedColors = """
        aliceblue:f0f8ff antiquewhite:faebd7 aqua:00ffff aquamarine:7fffd4 azure:f0ffff beige:f5f5dc
        bisque:ffe4c4 black:000000 blanchedalmond:ffebcd blue:0000ff blueviolet:8a2be2 brown:a52a2a
        burlywood:deb887 cadetblue:5f9ea0 chartreuse:7fff00 chocolate:d2691e coral:ff7f50
        cornflowerblue:6495ed cornsilk:fff8dc crimson:dc143c cyan:00ffff darkblue:00008b darkcyan:008b8b
        darkgoldenrod:b8860b darkgray:a9a9a9 darkgreen:006400 darkgrey:a9a9a9 darkkhaki:bdb76b
        darkmagenta:8b008b darkolivegreen:556b2f darkorange:ff8c00 darkorchid:9932cc darkred:8b0000
        darksalmon:e9967a darkseagreen:8fbc8f darkslateblue:483d8b darkslategray:2f4f4f
        darkslategrey:2f4f4f darkturquoise:00ced1 darkviolet:9400d3 deeppink:ff1493 deepskyblue:00bfff
        dimgray:696969 dimgrey:696969 dodgerblue:1e90ff firebrick:b22222 floralwhite:fffaf0
        forestgreen:228b22 fuchsia:ff00ff gainsboro:dcdcdc ghostwhite:f8f8ff gold:ffd700
        goldenrod:daa520 gray:808080 green:008000 greenyellow:adff2f grey:808080 honeydew:f0fff0
        hotpink:ff69b4 indianred:cd5c5c indigo:4b0082 ivory:fffff0 khaki:f0e68c lavender:e6e6fa
        lavenderblush:fff0f5 lawngreen:7cfc00 lemonchiffon:fffacd lightblue:add8e6 lightcoral:f08080
        lightcyan:e0ffff lightgoldenrodyellow:fafad2 lightgray:d3d3d3 lightgreen:90ee90 lightgrey:d3d3d3
        lightpink:ffb6c1 lightsalmon:ffa07a lightseagreen:20b2aa lightskyblue:87cefa
        lightslategray:778899 lightslategrey:778899 lightsteelblue:b0c4de lightyellow:ffffe0 lime:00ff00
        limegreen:32cd32 linen:faf0e6 magenta:ff00ff maroon:800000 mediumaquamarine:66cdaa
        mediumblue:0000cd mediumorchid:ba55d3 mediumpurple:9370db mediumseagreen:3cb371
        mediumslateblue:7b68ee mediumspringgreen:00fa9a mediumturquoise:48d1cc mediumvioletred:c71585
        midnightblue:191970 mintcream:f5fffa mistyrose:ffe4e1 moccasin:ffe4b5 navajowhite:ffdead
        navy:000080 oldlace:fdf5e6 olive:808000 olivedrab:6b8e23 orange:ffa500 orangered:ff4500
        orchid:da70d6 palegoldenrod:eee8aa palegreen:98fb98 paleturquoise:afeeee palevioletred:db7093
        papayawhip:ffefd5 peachpuff:ffdab9 peru:cd853f pink:ffc0cb plum:dda0dd powderblue:b0e0e6
        purple:800080 rebeccapurple:663399 red:ff0000 rosybrown:bc8f8f royalblue:4169e1
        saddlebrown:8b4513 salmon:fa8072 sandybrown:f4a460 seagreen:2e8b57 seashell:fff5ee sienna:a0522d
        silver:c0c0c0 skyblue:87ceeb slateblue:6a5acd slategray:708090 slategrey:708090 snow:fffafa
        springgreen:00ff7f steelblue:4682b4 tan:d2b48c teal:008080 thistle:d8bfd8 tomato:ff6347
        turquoise:40e0d0 violet:ee82ee wheat:f5deb3 white:ffffff whitesmoke:f5f5f5 yellow:ffff00
        yellowgreen:9acd32
        """
}
