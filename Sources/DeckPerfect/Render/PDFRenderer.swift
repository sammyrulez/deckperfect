import Foundation
import CoreGraphics
import CoreText

public struct RenderWarning {
    public var slideIndex: Int?
    public var message: String

    public init(slideIndex: Int?, message: String) {
        self.slideIndex = slideIndex
        self.message = message
    }
}

public struct RenderReport {
    public var warnings: [RenderWarning] = []
    public var missingFonts: [String] = []
    /// The font substitutions that were actually applied.
    public var fontResolutions: [FontResolver.Resolution] = []
    public var missingImages: [String] = []
    public var unsupportedResources: [String] = []
    public var slidesRendered = 0
}

public enum RenderError: Error, CustomStringConvertible {
    case cannotCreatePDF(URL)

    public var description: String {
        switch self {
        case .cannotCreatePDF(let url): return "Cannot create the PDF at \(url.path)"
        }
    }
}

public struct PDFRenderer {
    public struct Options {
        public var includePresenterNotes = false
        public var debugFrames = false
        public var forceAutoscale = false
        /// The count `slide-count` shows, when the pages are not the whole deck
        /// (an export of some slides, or of every build step); `nil` is the
        /// number of slides of the deck.
        public var totalSlides: Int?
        public init() {}
    }

    private let deck: SlideDeck
    private let resolver: StylesheetResolver
    private let images: ImageLoader
    private let options: Options
    private let drawer: SlideDrawer

    public init(deck: SlideDeck, resolver: StylesheetResolver,
                images: ImageLoader, options: Options = Options()) {
        self.deck = deck
        self.resolver = resolver
        self.images = images
        self.options = options
        self.drawer = SlideDrawer(images: images, debugFrames: options.debugFrames)
    }

    public func render(to url: URL) throws -> RenderReport {
        var report = RenderReport()
        // The anchors must be known before drawing: a link to a destination that
        // was never declared would produce a dangling reference, and the PDF
        // would come out malformed.
        let defined = Set(deck.slides.flatMap(\.anchors))
        var referenced: [(name: String, slide: Int)] = []
        let size = deck.options.aspectRatio.size
        var mediaBox = CGRect(origin: .zero, size: size)

        var info: [CFString: Any] = [:]
        if let title = deck.options.title { info[kCGPDFContextTitle] = title }
        info[kCGPDFContextCreator] = "deckperfect"

        guard let ctx = CGContext(url as CFURL, mediaBox: &mediaBox, info as CFDictionary) else {
            throw RenderError.cannotCreatePDF(url)
        }

        for slide in deck.slides {
            var slide = slide
            if options.forceAutoscale { slide.options.autoscale = true }

            let hasFooter = !(slide.options.hideFooter ?? false)
                && !(slide.options.footerText?.isEmpty ?? true)
            let attributes = slide.attributes(deck: deck.options, hasFooter: hasFooter)
            let sheet = resolver.stylesheet(for: attributes)

            let layout = SlideLayout(slide: slide, sheet: sheet, deck: deck.options,
                                     images: images, totalSlides: options.totalSlides ?? deck.slides.count)
            let result = layout.layout()

            referenced += draw(result, slide: slide, anchors: defined,
                               in: ctx, mediaBox: mediaBox)
            report.slidesRendered += 1

            if result.overflow > 1 {
                let note = layout.autoscaleEnabled
                    ? "the content overflows by \(Int(result.overflow.rounded())) pt even after autoscale"
                    : "the content overflows by \(Int(result.overflow.rounded())) pt (autoscale off)"
                report.warnings.append(RenderWarning(slideIndex: slide.index, message: note))
            }

            if options.includePresenterNotes, !slide.presenterNotes.isEmpty {
                drawPresenterNotes(slide, sheet: sheet, in: ctx, mediaBox: mediaBox)
            }
        }

        ctx.closePDF()

        for target in referenced where !defined.contains(target.name) {
            report.warnings.append(RenderWarning(
                slideIndex: target.slide,
                message: "internal link with no destination: «#\(target.name)»"
                    + " — no slide declares <a name=\"\(target.name)\"/>"))
        }

        report.missingFonts = FontResolver.shared.reportMissing()
        report.fontResolutions = FontResolver.shared.reportResolutions()
        report.missingImages = Array(Set(images.report.missing)).sorted()
        report.unsupportedResources = Array(Set(images.report.unsupported)).sorted()
        return report
    }

    // MARK: - Drawing

    /// Draws the page and returns the names of the internal destinations used.
    private func draw(_ result: SlideLayoutResult, slide: Slide, anchors: Set<String>,
                      in ctx: CGContext, mediaBox: CGRect) -> [(name: String, slide: Int)] {
        ctx.beginPDFPage(nil)
        ctx.saveGState()

        // The destination points at the top edge of the slide: arriving from the
        // link one sees the whole page, not the spot the anchor was written at.
        for anchor in slide.anchors {
            ctx.addDestination(anchor as CFString, at: CGPoint(x: 0, y: mediaBox.height))
        }

        drawer.draw(result, in: ctx, canvasSize: mediaBox.size)

        // The links are read off the nodes after drawing: drawing is what collects them.
        var used: [(name: String, slide: Int)] = []
        for item in result.content + result.chrome {
            used += annotate(item.node, in: ctx, slide: slide.index, anchors: anchors)
        }

        ctx.restoreGState()
        ctx.endPDFPage()
        return used
    }

    /// Turns the rectangles collected by the node into PDF annotations: an
    /// external link becomes a URI action, and one starting with `#` a jump to
    /// the slide that declares that anchor.
    private func annotate(_ node: SlideNode, in ctx: CGContext, slide: Int,
                          anchors: Set<String>) -> [(name: String, slide: Int)] {
        var used: [(name: String, slide: Int)] = []
        for link in node.drawnLinks {
            // A sliver of vertical margin: the bare rectangle is awkward to click.
            let rect = link.rect.insetBy(dx: 0, dy: -1)
            if link.url.hasPrefix("#") {
                let name = String(link.url.dropFirst())
                guard !name.isEmpty else { continue }
                used.append((name, slide))
                guard anchors.contains(name) else { continue }
                ctx.setDestination(name as CFString, for: rect)
            } else if let url = URL(string: link.url) {
                ctx.setURL(url as CFURL, for: rect)
            }
        }
        return used
    }

    private func drawPresenterNotes(_ slide: Slide, sheet: Stylesheet,
                                    in ctx: CGContext, mediaBox: CGRect) {
        ctx.beginPDFPage(nil)
        ctx.saveGState()
        ctx.setFillColor(sheet.backgroundColor.cgColor)
        ctx.fill(mediaBox)

        let builder = AttributedBuilder(sheet: sheet, scale: 1)
        let style = sheet.style(.presenterNotes)
        let paragraph = builder.paragraphStyle(for: style)
        let string = NSMutableAttributedString()
        for (index, note) in slide.presenterNotes.enumerated() {
            if index > 0 {
                string.append(NSAttributedString(
                    string: "\n", attributes: builder.attributes(for: style, paragraph: paragraph)))
            }
            string.append(builder.build(note, base: .presenterNotes, paragraph: paragraph))
        }
        let width = mediaBox.width - sheet.contentInsets.left - sheet.contentInsets.right
        let block = TextBlock(attributed: string, width: width)
        block.draw(in: ctx,
                   topLeft: CGPoint(x: sheet.contentInsets.left, y: sheet.contentInsets.top),
                   canvasHeight: mediaBox.height)

        ctx.restoreGState()
        ctx.endPDFPage()
    }
}
