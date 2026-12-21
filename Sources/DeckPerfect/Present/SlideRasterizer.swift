import Foundation
import CoreGraphics

/// Brings a slide at a given build step onto the screen: it lays it out and
/// rasterises it into a bitmap of the requested pixel size.
///
/// Layouts and bitmaps have separate caches: everything is laid out at startup,
/// but the bitmaps only live in a sliding window around the current slide (a
/// long deck with many steps at 4K would otherwise run into gigabytes).
public final class SlideRasterizer {
    private struct Key: Hashable {
        let slide: Int
        let step: Int
    }

    private let deck: SlideDeck
    private let resolver: StylesheetResolver
    private let images: ImageLoader
    private let forceAutoscale: Bool
    private let drawer: SlideDrawer

    private var layouts: [Key: SlideLayoutResult] = [:]
    private var rasters: [Key: CGImage] = [:]
    /// The cached keys, from the least to the most recently used.
    private var recent: [Key] = []
    /// How many bitmaps are kept in total. The per-slide window is not enough: a
    /// single slide with thirty steps at 4K would on its own be nearly a gigabyte
    /// of frames, which is precisely what the sliding window must avoid.
    private static let maxRasters = 8
    /// The size the cached bitmaps are rasterised at.
    private var rasterSize: CGSize = .zero

    public init(deck: SlideDeck, resolver: StylesheetResolver,
                images: ImageLoader, forceAutoscale: Bool) {
        self.deck = deck
        self.resolver = resolver
        self.images = images
        self.forceAutoscale = forceAutoscale
        self.drawer = SlideDrawer(images: images, debugFrames: false)
    }

    /// Lays out the slide at the given step. The step changes what is visible,
    /// never the metrics. `slideIndex` must be a valid index into the deck: out
    /// of range is a programming error and the program stops.
    public func layout(slideIndex: Int, step: Int) -> SlideLayoutResult {
        let key = Key(slide: slideIndex, step: step)
        if let cached = layouts[key] { return cached }

        var slide = deck.slides[slideIndex].atBuildStep(step)
        if forceAutoscale { slide.options.autoscale = true }
        let hasFooter = !(slide.options.hideFooter ?? false)
            && !(slide.options.footerText?.isEmpty ?? true)
        let attributes = slide.attributes(deck: deck.options, hasFooter: hasFooter)
        let sheet = resolver.stylesheet(for: attributes)
        let result = SlideLayout(slide: slide, sheet: sheet, deck: deck.options,
                                 images: images, totalSlides: deck.slides.count).layout()
        layouts[key] = result
        return result
    }

    /// The slide rasterised at `pixelSize`. When the size changes the cached
    /// bitmaps are no longer valid and are dropped; the layouts stay.
    public func image(slideIndex: Int, step: Int, pixelSize: CGSize) -> CGImage? {
        let width = Int(pixelSize.width.rounded())
        let height = Int(pixelSize.height.rounded())
        guard width > 0, height > 0 else { return nil }

        if pixelSize != rasterSize {
            rasters.removeAll()
            recent.removeAll()
            rasterSize = pixelSize
        }
        let key = Key(slide: slideIndex, step: step)
        if let cached = rasters[key] {
            touch(key)
            return cached
        }

        let result = layout(slideIndex: slideIndex, step: step)
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }

        // Drawing thinks in the coordinate system of the slide: the context is scaled.
        ctx.scaleBy(x: CGFloat(width) / result.size.width,
                    y: CGFloat(height) / result.size.height)
        drawer.draw(result, in: ctx, canvasSize: result.size)

        guard let image = ctx.makeImage() else { return nil }
        rasters[key] = image
        touch(key)
        return image
    }

    /// Marks the key as the freshest and drops the oldest ones past the cap.
    private func touch(_ key: Key) {
        if let position = recent.firstIndex(of: key) { recent.remove(at: position) }
        recent.append(key)
        while recent.count > SlideRasterizer.maxRasters {
            rasters.removeValue(forKey: recent.removeFirst())
        }
    }

    /// Frees the bitmaps of the slides outside the window; the layouts stay.
    /// Inside the window the LRU cap remains the last line of defence: one slide
    /// has as many steps as the deck decides.
    public func dropRaster(outside range: ClosedRange<Int>) {
        rasters = rasters.filter { range.contains($0.key.slide) }
        recent = recent.filter { rasters[$0] != nil }
    }

    /// Forgets layouts and bitmaps of the given slides, every step: the next
    /// request lays them out again. It is what a linked dataset that changed on
    /// disk calls for — the chart must be composed anew, the rest of the deck
    /// stays as it is.
    public func invalidate(slides: Set<Int>) {
        layouts = layouts.filter { !slides.contains($0.key.slide) }
        rasters = rasters.filter { !slides.contains($0.key.slide) }
        recent = recent.filter { rasters[$0] != nil }
    }

    /// How many bitmaps are cached right now. The tests need it: the cap is the
    /// reason a long deck with many steps does not fill memory.
    public var cachedRasterCount: Int { rasters.count }

    /// The rectangle the content sits in, at its own aspect ratio, centred in the
    /// canvas: what is left over are the bars.
    public static func fittedRect(content: CGSize, in canvas: CGSize) -> CGRect {
        guard content.width > 0, content.height > 0 else { return CGRect(origin: .zero, size: canvas) }
        let scale = min(canvas.width / content.width, canvas.height / content.height)
        let size = CGSize(width: content.width * scale, height: content.height * scale)
        return CGRect(x: (canvas.width - size.width) / 2,
                      y: (canvas.height - size.height) / 2,
                      width: size.width, height: size.height)
    }
}
