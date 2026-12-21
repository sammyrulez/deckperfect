import Foundation
import CoreText
import CoreGraphics

public let deckStrikethroughAttribute = "DeckStrikethrough" as NSString
public let deckLinkURLAttribute = "DeckLinkURL" as NSString
public let deckMathAttribute = "DeckMath" as NSString

/// An inline formula, already turned into artwork, with the space it has
/// reserved on the line. CoreText treats it as an opaque glyph; it is drawn by
/// `TextBlock`, in the same pass over the runs that the strikethrough needs.
public final class InlineMath {
    public let image: SVGImage
    public let size: CGSize
    public let descent: CGFloat
    public let color: CGColor

    init(image: SVGImage, size: CGSize, descent: CGFloat, color: CGColor) {
        self.image = image
        self.size = size
        self.descent = descent
        self.color = color
    }
}

/// Builds an `NSAttributedString` with CoreText attributes from the inline tree.
public struct AttributedBuilder {
    public let sheet: Stylesheet
    public let scale: CGFloat
    private let fonts = FontResolver.shared

    public init(sheet: Stylesheet, scale: CGFloat = 1) {
        self.sheet = sheet
        self.scale = scale
    }

    // MARK: - Base attributes

    public func attributes(for style: ResolvedStyle,
                           paragraph: CTParagraphStyle? = nil) -> [NSAttributedString.Key: Any] {
        let scaled = style.scaled(by: scale)
        var attrs: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): fonts.font(for: scaled),
            .init(kCTForegroundColorAttributeName as String): scaled.color.cgColor,
        ]
        if scaled.kern != 0 {
            attrs[.init(kCTKernAttributeName as String)] = scaled.kern
        }
        if scaled.underlineStyle != 0 {
            attrs[.init(kCTUnderlineStyleAttributeName as String)] = scaled.underlineStyle
        }
        attrs[.init(kCTParagraphStyleAttributeName as String)] =
            paragraph ?? paragraphStyle(for: scaled)
        return attrs
    }

    public func paragraphStyle(for style: ResolvedStyle,
                               firstLineHeadIndent: CGFloat = 0,
                               headIndent: CGFloat = 0,
                               tabStop: CGFloat? = nil,
                               overrideAlignment: TextAlign? = nil,
                               lineBreakMode: CTLineBreakMode? = nil) -> CTParagraphStyle {
        var settings: [CTParagraphStyleSetting] = []
        var alignment = ctAlignment(overrideAlignment ?? style.alignment)
        var lineHeightMultiple = style.lineHeightMultiple
        var spacing = style.paragraphSpacing
        var spacingBefore = style.paragraphSpacingBefore
        var first = firstLineHeadIndent
        var head = headIndent

        withUnsafeMutablePointer(to: &alignment) { p in
            settings.append(CTParagraphStyleSetting(spec: .alignment,
                                                    valueSize: MemoryLayout<CTTextAlignment>.size,
                                                    value: p))
        }
        withUnsafeMutablePointer(to: &lineHeightMultiple) { p in
            settings.append(CTParagraphStyleSetting(spec: .lineHeightMultiple,
                                                    valueSize: MemoryLayout<CGFloat>.size,
                                                    value: p))
        }
        withUnsafeMutablePointer(to: &spacing) { p in
            settings.append(CTParagraphStyleSetting(spec: .paragraphSpacing,
                                                    valueSize: MemoryLayout<CGFloat>.size,
                                                    value: p))
        }
        withUnsafeMutablePointer(to: &spacingBefore) { p in
            settings.append(CTParagraphStyleSetting(spec: .paragraphSpacingBefore,
                                                    valueSize: MemoryLayout<CGFloat>.size,
                                                    value: p))
        }
        withUnsafeMutablePointer(to: &first) { p in
            settings.append(CTParagraphStyleSetting(spec: .firstLineHeadIndent,
                                                    valueSize: MemoryLayout<CGFloat>.size,
                                                    value: p))
        }
        withUnsafeMutablePointer(to: &head) { p in
            settings.append(CTParagraphStyleSetting(spec: .headIndent,
                                                    valueSize: MemoryLayout<CGFloat>.size,
                                                    value: p))
        }
        if var mode = lineBreakMode {
            withUnsafeMutablePointer(to: &mode) { p in
                settings.append(CTParagraphStyleSetting(spec: .lineBreakMode,
                                                        valueSize: MemoryLayout<CTLineBreakMode>.size,
                                                        value: p))
            }
        }

        var style: CTParagraphStyle!
        if let tabStop {
            let tab = CTTextTabCreate(.left, Double(tabStop), nil)
            var tabs: CFArray = [tab] as CFArray
            withUnsafeMutablePointer(to: &tabs) { p in
                settings.append(CTParagraphStyleSetting(spec: .tabStops,
                                                        valueSize: MemoryLayout<CFArray>.size,
                                                        value: p))
                style = CTParagraphStyleCreate(settings, settings.count)
            }
        } else {
            style = CTParagraphStyleCreate(settings, settings.count)
        }
        return style
    }

    private func ctAlignment(_ align: TextAlign) -> CTTextAlignment {
        switch align {
        case .left: return .left
        case .center: return .center
        case .right: return .right
        case .justified: return .justified
        case .natural: return .natural
        }
    }

    // MARK: - Inline → attributed string

    /// `context` tells apart text inside a header (for the `header.strong` overrides).
    public func build(_ nodes: [Inline], base role: StyleRole,
                      context: String? = nil,
                      paragraph: CTParagraphStyle? = nil) -> NSMutableAttributedString {
        let baseStyle = sheet.style(role)
        let out = NSMutableAttributedString()
        append(nodes, to: out, style: baseStyle, base: baseStyle,
               context: context, paragraph: paragraph)
        return out
    }

    private func append(_ nodes: [Inline], to out: NSMutableAttributedString,
                        style: ResolvedStyle, base: ResolvedStyle,
                        context: String?, paragraph: CTParagraphStyle?,
                        strikethrough: Bool = false, linkURL: String? = nil) {
        for node in nodes {
            switch node {
            case .text(let raw):
                let text = apply(letterCase: style.letterCase, to: raw)
                var attrs = attributes(for: style, paragraph: paragraph)
                if strikethrough { attrs[.init(deckStrikethroughAttribute as String)] = true }
                if let linkURL { attrs[.init(deckLinkURLAttribute as String)] = linkURL }
                out.append(NSAttributedString(string: text, attributes: attrs))

            case .strong(let children):
                append(children, to: out, style: variant(of: style, base: base, kind: .strong,
                                                         context: context),
                       base: base, context: context, paragraph: paragraph,
                       strikethrough: strikethrough, linkURL: linkURL)

            case .emphasis(let children):
                append(children, to: out, style: variant(of: style, base: base, kind: .emphasis,
                                                         context: context),
                       base: base, context: context, paragraph: paragraph,
                       strikethrough: strikethrough, linkURL: linkURL)

            case .strikethrough(let children):
                append(children, to: out, style: style, base: base, context: context,
                       paragraph: paragraph, strikethrough: true, linkURL: linkURL)

            case .code(let text):
                var inlineStyle = sheet.style(.inlineCodeBlock)
                // The size follows the context, not the absolute value of the theme.
                inlineStyle.size = style.size * 0.88
                inlineStyle.color = style.color
                var attrs = attributes(for: inlineStyle, paragraph: paragraph)
                if strikethrough { attrs[.init(deckStrikethroughAttribute as String)] = true }
                out.append(NSAttributedString(string: text, attributes: attrs))

            case .link(let children, let url):
                var linkStyle = style
                linkStyle.color = sheet.style(.link).color
                linkStyle.underlineStyle = sheet.style(.link).underlineStyle
                append(children, to: out, style: linkStyle, base: base, context: context,
                       paragraph: paragraph, strikethrough: strikethrough, linkURL: url)

            case .footnoteReference(let name):
                var refStyle = style
                refStyle.size = style.size * 0.65
                let attrs = attributes(for: refStyle, paragraph: paragraph)
                out.append(NSAttributedString(string: name, attributes: attrs))

            case .image(let ref):
                // Inline images are not embedded in the text in this version:
                // they appear as alternative text.
                guard !ref.alt.isEmpty else { continue }
                out.append(NSAttributedString(string: ref.alt,
                                              attributes: attributes(for: style, paragraph: paragraph)))

            case .lineBreak:
                out.append(NSAttributedString(string: "\u{2028}",
                                              attributes: attributes(for: style, paragraph: paragraph)))

            case .math(let tex):
                append(math: tex, to: out, style: style, paragraph: paragraph)

            case .anchor:
                // It only declares a destination: nothing shows up in the text.
                continue
            }
        }
    }

    /// Inserts an inline formula.
    ///
    /// MathJax states the size in `ex` and `em` precisely so that it follows the
    /// surrounding text: multiplying by the metrics of the current font is
    /// enough. `vertical-align` says how far the formula drops below the baseline.
    private func append(math tex: String, to out: NSMutableAttributedString,
                        style: ResolvedStyle, paragraph: CTParagraphStyle?) {
        let scaled = style.scaled(by: scale)
        var attrs = attributes(for: style, paragraph: paragraph)
        guard let image = MathEngine.shared.image(for: tex, display: false) else {
            // Without the engine the TeX source is left: it is visible that
            // something is missing, but no content is lost.
            out.append(NSAttributedString(string: tex, attributes: attrs))
            return
        }
        let font = fonts.font(for: scaled)
        let xHeight = CTFontGetXHeight(font)
        let em = CTFontGetSize(font)
        let width = image.declaredWidth?.points(fontSize: em, xHeight: xHeight)
            ?? (image.aspectRatio * em)
        let height = image.declaredHeight?.points(fontSize: em, xHeight: xHeight) ?? em
        let descent = max(-(image.verticalAlign?.points(fontSize: em, xHeight: xHeight) ?? 0), 0)
        let math = InlineMath(image: image, size: CGSize(width: width, height: height),
                              descent: descent, color: scaled.color.cgColor)

        var callbacks = CTRunDelegateCallbacks(
            version: kCTRunDelegateCurrentVersion,
            dealloc: { pointer in
                Unmanaged<InlineMath>.fromOpaque(pointer).release()
            },
            getAscent: { pointer in
                let math = Unmanaged<InlineMath>.fromOpaque(pointer).takeUnretainedValue()
                return math.size.height - math.descent
            },
            getDescent: { pointer in
                Unmanaged<InlineMath>.fromOpaque(pointer).takeUnretainedValue().descent
            },
            getWidth: { pointer in
                Unmanaged<InlineMath>.fromOpaque(pointer).takeUnretainedValue().size.width
            })
        guard let delegate = CTRunDelegateCreate(
            &callbacks, Unmanaged.passRetained(math).toOpaque()) else {
            out.append(NSAttributedString(string: tex, attributes: attrs))
            return
        }
        attrs[.init(kCTRunDelegateAttributeName as String)] = delegate
        attrs[.init(deckMathAttribute as String)] = math
        // U+FFFC is the placeholder CoreText expects for an embedded object.
        out.append(NSAttributedString(string: "\u{FFFC}", attributes: attrs))
    }

    private enum VariantKind { case strong, emphasis }

    /// Every role has three variants (text, strong, emphasis), and inside a
    /// header the `overrides` apply.
    private func variant(of style: ResolvedStyle, base: ResolvedStyle,
                         kind: VariantKind, context: String?) -> ResolvedStyle {
        let suffix = kind == .strong ? "strong" : "emphasis"
        var source: ResolvedStyle
        if let context, let override = sheet.override("\(context).\(suffix)") {
            source = override
        } else {
            source = sheet.style(kind == .strong ? .strong : .emphasis)
        }
        // Size and leading stay the ones of the context.
        var out = style
        out.fontName = source.fontName
        out.weight = source.weight
        out.italic = source.italic || (kind == .emphasis && source.weight == style.weight)
        if source.color != sheet.style(.paragraph).color { out.color = source.color }
        return out
    }

    private func apply(letterCase: LetterCase, to text: String) -> String {
        switch letterCase {
        case .none: return text
        case .uppercase: return text.uppercased()
        case .lowercase: return text.lowercased()
        case .capitalize: return text.capitalized
        }
    }
}
