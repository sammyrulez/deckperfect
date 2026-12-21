import Foundation
import CoreText

/// What a chart borrows from the slide it sits in: fonts, colours, palette.
///
/// A chart should look like the deck, not like the stock Plot page: the axes
/// and labels take the paragraph font and the text colour, the title takes the
/// first header's font and colour, subtitle and caption a muted text colour,
/// the background is the slide's. Sizes are in Plot's own scale (a 640-pixel
/// chart): the figure is then scaled onto the slide as a whole, so they keep
/// their proportions with the chart.
public struct PlotTheme: Equatable {
    /// A CSS `font-family` list.
    public var font: String
    public var titleFont: String
    /// A CSS weight, 100…900.
    public var titleWeight: Int
    public var text: ColorValue
    public var title: ColorValue
    public var muted: ColorValue
    public var background: ColorValue
    /// The categorical palette, empty to leave Plot's default scheme.
    public var palette: [ColorValue]

    /// Legends.
    public var fontSize: Double = 11
    /// Axes and marks: Plot's own 10 pixels, which its margins are computed for.
    public var axisSize: Double = 10
    public var titleSize: Double = 20
    public var subtitleSize: Double = 15
    public var captionSize: Double = 12

    public init(font: String = "system-ui, sans-serif", titleFont: String? = nil,
                titleWeight: Int = 700, text: ColorValue = .black, title: ColorValue? = nil,
                muted: ColorValue? = nil, background: ColorValue = .white,
                palette: [ColorValue] = []) {
        self.font = font
        self.titleFont = titleFont ?? font
        self.titleWeight = titleWeight
        self.text = text
        self.title = title ?? text
        self.muted = muted ?? background.blended(with: text, amount: 0.65)
        self.background = background
        self.palette = palette
    }

    /// The theme of a chart on a slide: `[.plot-graph: …]` colours win over the
    /// theme's accents.
    public static func make(sheet: Stylesheet, options: GraphOptions, textColor: ColorValue,
                            background: ColorValue) -> PlotTheme {
        let paragraph = sheet.style(.paragraph)
        let header = sheet.style(.header(1))
        let palette = options.colors.isEmpty
            ? accentPalette(candidates: sheet.codeColors + [sheet.style(.link).color, header.color],
                            background: background)
            : options.colors
        return PlotTheme(font: cssFontFamily(for: paragraph),
                         titleFont: cssFontFamily(for: header),
                         titleWeight: cssWeight(header.weight),
                         text: textColor,
                         title: header.color,
                         background: background,
                         palette: palette)
    }

    /// The theme colours that can tell series apart: visible on the background
    /// (contrast ratio of at least 1.6), with some colour in them (greys and
    /// near-blacks are the text, not a series), and not near-duplicates of one
    /// another.
    /// Fewer than three is no palette at all — Plot's default scheme reads
    /// better than two colours cycling.
    public static func accentPalette(candidates: [ColorValue], background: ColorValue) -> [ColorValue] {
        var out: [ColorValue] = []
        for color in candidates.map(\.opaque) {
            guard contrast(color, background) >= 1.6 else { continue }
            let chroma = max(color.red, color.green, color.blue) - min(color.red, color.green, color.blue)
            guard chroma >= 0.18 else { continue }
            let distinct = out.allSatisfy { other in
                abs(other.red - color.red) + abs(other.green - color.green)
                    + abs(other.blue - color.blue) > 0.24
            }
            if distinct { out.append(color) }
            if out.count == 8 { break }
        }
        return out.count >= 3 ? out : []
    }

    static func contrast(_ a: ColorValue, _ b: ColorValue) -> Double {
        let la = a.relativeLuminance, lb = b.relativeLuminance
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// The family WebKit must draw with: the one `FontResolver` settled on —
    /// the free substitute when the theme's font is not installed — named by
    /// family and by PostScript name, then the system font.
    static func cssFontFamily(for style: ResolvedStyle) -> String {
        let font = FontResolver.shared.font(for: style)
        let family = CTFontCopyFamilyName(font) as String
        let postScript = CTFontCopyPostScriptName(font) as String
        var names: [String] = []
        for name in [family, postScript] where !name.isEmpty && !names.contains(name) {
            names.append(name)
        }
        return (names.map { "\"\($0.replacingOccurrences(of: "\"", with: ""))\"" }
            + ["system-ui", "sans-serif"]).joined(separator: ", ")
    }

    static func cssWeight(_ weight: FontWeight) -> Int {
        switch weight {
        case .ultralight: return 100
        case .thin: return 200
        case .light: return 300
        case .regular: return 400
        case .medium: return 500
        case .semibold: return 600
        case .bold: return 700
        case .heavy: return 800
        case .black: return 900
        }
    }

    /// The object the page reads as `request.theme`.
    var dictionary: [String: Any] {
        [
            "font": font, "titleFont": titleFont, "titleWeight": titleWeight,
            "text": text.hexString, "title": title.hexString, "muted": muted.hexString,
            "palette": palette.map(\.hexString),
            "fontSize": fontSize, "axisSize": axisSize, "titleSize": titleSize,
            "subtitleSize": subtitleSize, "captionSize": captionSize,
        ]
    }
}
