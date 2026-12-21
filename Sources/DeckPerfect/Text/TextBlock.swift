import Foundation
import CoreText
import CoreGraphics

/// A block of text laid out with CoreText, exposing the typographic metrics the
/// baseline→cap-height spacing needs.
public final class TextBlock {
    /// The rectangle a link occupies, in page space, together with its original
    /// destination. It is what creates the annotation in the PDF.
    public struct LinkBox {
        public let rect: CGRect
        public let url: String
    }

    /// The links met during the last `draw`. The coordinates only make sense
    /// against the context the block was drawn into.
    public private(set) var drawnLinks: [LinkBox] = []

    public let attributed: NSAttributedString
    public let width: CGFloat
    public private(set) var size: CGSize = .zero

    /// Distance from the top edge of the block to the cap-height of the first line.
    public private(set) var topToCapHeight: CGFloat = 0
    /// Distance from the top edge of the block to the baseline of the first line.
    public private(set) var topToFirstBaseline: CGFloat = 0
    /// Distance from the top edge of the block to the baseline of the last line.
    public private(set) var topToLastBaseline: CGFloat = 0
    /// Unused space below the last baseline (descender + leading).
    public private(set) var bottomUnusedSpace: CGFloat = 0

    private var framesetter: CTFramesetter
    private var lineOrigins: [CGPoint] = []
    private var lines: [CTLine] = []

    public init(attributed: NSAttributedString, width: CGFloat) {
        self.attributed = attributed
        self.width = max(width, 1)
        self.framesetter = CTFramesetterCreateWithAttributedString(attributed)
        measure()
    }

    private func measure() {
        guard attributed.length > 0 else { return }
        let constraints = CGSize(width: width, height: .greatestFiniteMagnitude)
        var fitRange = CFRange()
        let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter, CFRange(location: 0, length: 0), nil, constraints, &fitRange)
        // CoreText rounds down: a sliver of margin keeps the last line from being clipped.
        // A centred, right-aligned or justified block keeps the whole width it was
        // given: CoreText aligns the lines inside the frame, so a frame as narrow
        // as the text would leave a centred title pinned to the left margin.
        let natural = min(ceil(suggested.width), width)
        let spansWidth = width < 1_000_000 && alignsAcrossWidth
        size = CGSize(width: spansWidth ? width : natural, height: ceil(suggested.height) + 1)

        let path = CGPath(rect: CGRect(origin: .zero, size: size), transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)
        lines = (CTFrameGetLines(frame) as? [CTLine]) ?? []
        guard !lines.isEmpty else { return }

        lineOrigins = Array(repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &lineOrigins)

        // The origins are in CoreText space (y upwards, origin at the bottom).
        let firstBaselineFromBottom = lineOrigins[0].y
        let lastBaselineFromBottom = lineOrigins[lines.count - 1].y
        topToFirstBaseline = size.height - firstBaselineFromBottom
        topToLastBaseline = size.height - lastBaselineFromBottom
        topToCapHeight = topToFirstBaseline - capHeight(of: lines[0])

        var descent: CGFloat = 0
        var ascent: CGFloat = 0
        var leading: CGFloat = 0
        CTLineGetTypographicBounds(lines[lines.count - 1], &ascent, &descent, &leading)
        bottomUnusedSpace = max(size.height - topToLastBaseline - descent, 0)
    }

    /// Whether some paragraph is centred, right-aligned or justified.
    private var alignsAcrossWidth: Bool {
        var found = false
        let key = NSAttributedString.Key(kCTParagraphStyleAttributeName as String)
        attributed.enumerateAttribute(key, in: NSRange(location: 0, length: attributed.length)) {
            value, _, stop in
            guard let value, CFGetTypeID(value as CFTypeRef) == CTParagraphStyleGetTypeID() else { return }
            let style = value as! CTParagraphStyle
            var alignment = CTTextAlignment.left
            CTParagraphStyleGetValueForSpecifier(style, .alignment,
                                                 MemoryLayout<CTTextAlignment>.size, &alignment)
            if alignment == .center || alignment == .right || alignment == .justified {
                found = true
                stop.pointee = true
            }
        }
        return found
    }

    /// Merges adjacent runs of the same link into a single rectangle: a bold
    /// word inside a link must not become an area of its own.
    private func appendLink(_ rect: CGRect, url: String) {
        if let last = drawnLinks.last, last.url == url,
           abs(last.rect.minY - rect.minY) < 0.5,
           abs(last.rect.maxX - rect.minX) < 0.5 {
            drawnLinks[drawnLinks.count - 1] = LinkBox(
                rect: last.rect.union(rect), url: url)
            return
        }
        drawnLinks.append(LinkBox(rect: rect, url: url))
    }

    /// The cap-height of the dominant font of the line (the first non-empty run).
    private func capHeight(of line: CTLine) -> CGFloat {
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { return 0 }
        var best: CGFloat = 0
        for run in runs {
            let attrs = CTRunGetAttributes(run) as NSDictionary
            guard let font = attrs[kCTFontAttributeName as String] else { continue }
            let ctFont = font as! CTFont
            best = max(best, CTFontGetCapHeight(ctFont))
        }
        if best == 0 {
            var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
            CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
            best = ascent * 0.72
        }
        return best
    }

    public var isEmpty: Bool { attributed.length == 0 }

    /// Draws the block with its top-left corner at `topLeft`, into a context
    /// whose origin is at the bottom left and whose height is `canvasHeight`.
    public func draw(in ctx: CGContext, topLeft: CGPoint, canvasHeight: CGFloat) {
        guard attributed.length > 0 else { return }
        let rect = CGRect(x: topLeft.x,
                          y: canvasHeight - topLeft.y - size.height,
                          width: size.width,
                          height: size.height)
        let path = CGPath(rect: rect, transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)

        drawnLinks = []
        ctx.saveGState()
        ctx.textMatrix = .identity
        CTFrameDraw(frame, ctx)
        drawDecorations(frame: frame, in: ctx)
        ctx.restoreGState()
    }

    /// CoreText knows nothing about strikethrough: we draw it ourselves over the
    /// marked runs. The same pass over the runs measures the link rectangles.
    private func drawDecorations(frame: CTFrame, in ctx: CGContext) {
        guard let frameLines = CTFrameGetLines(frame) as? [CTLine], !frameLines.isEmpty else { return }
        var origins = Array(repeating: CGPoint.zero, count: frameLines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        let bounds = CTFrameGetPath(frame).boundingBox

        for (index, line) in frameLines.enumerated() {
            guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { continue }
            var cursor: CGFloat = 0
            for run in runs {
                let attrs = CTRunGetAttributes(run) as NSDictionary
                var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
                let advance = CGFloat(CTRunGetTypographicBounds(
                    run, CFRange(location: 0, length: 0), &ascent, &descent, &leading))
                defer { cursor += advance }

                // The formula does not follow the text colour: an item hidden by
                // a build step (foreground at alpha 0) skips it by hand.
                let isInvisible = TextBlock.cgColor(attrs[kCTForegroundColorAttributeName as String])
                    .map { $0.alpha == 0 } ?? false
                if !isInvisible, let math = attrs[deckMathAttribute as String] as? InlineMath {
                    let x = bounds.minX + origins[index].x + cursor
                    let y = bounds.minY + origins[index].y - math.descent
                    math.image.draw(in: ctx,
                                    rect: CGRect(origin: CGPoint(x: x, y: y), size: math.size),
                                    color: math.color)
                }

                if let url = attrs[deckLinkURLAttribute as String] as? String, advance > 0 {
                    let box = CGRect(x: bounds.minX + origins[index].x + cursor,
                                     y: bounds.minY + origins[index].y - descent,
                                     width: advance, height: ascent + descent)
                    appendLink(box, url: url)
                }

                guard attrs[deckStrikethroughAttribute as String] != nil else { continue }
                guard let fontValue = attrs[kCTFontAttributeName as String] else { continue }
                let font = fontValue as! CTFont
                let color = TextBlock.cgColor(attrs[kCTForegroundColorAttributeName as String])
                    ?? CGColor(gray: 0, alpha: 1)
                let y = bounds.minY + origins[index].y + CTFontGetXHeight(font) * 0.38
                let x = bounds.minX + origins[index].x + cursor
                ctx.saveGState()
                ctx.setStrokeColor(color)
                ctx.setLineWidth(max(CTFontGetSize(font) * 0.055, 0.8))
                ctx.move(to: CGPoint(x: x, y: y))
                ctx.addLine(to: CGPoint(x: x + advance, y: y))
                ctx.strokePath()
                ctx.restoreGState()
            }
        }
    }

    /// The value of a CoreText attribute as a `CGColor`, when it really is one.
    /// On CoreFoundation types a conditional cast checks nothing, and a forced
    /// one brings the program down: look at the TypeID instead.
    private static func cgColor(_ value: Any?) -> CGColor? {
        guard let value else { return nil }
        let reference = value as CFTypeRef
        guard CFGetTypeID(reference) == CGColor.typeID else { return nil }
        return (reference as! CGColor)
    }

}
