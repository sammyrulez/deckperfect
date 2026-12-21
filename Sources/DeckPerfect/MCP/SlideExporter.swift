import Foundation
import CoreGraphics
import ImageIO

/// Writes what the render tools produce: PNG frames through `SlideRasterizer`,
/// the projector mode's code, and vector PDF through `PDFRenderer`.
///
/// Output is never published half-done: everything is written into a hidden
/// sibling first and moved into place at the end. An existing destination is
/// an error unless the call says `overwrite`, and then it is replaced whole.
enum SlideExporter {
    static let maxPixels = 8192

    /// The pixel size for a width at the deck's aspect ratio.
    static func pixelSize(width: Int, aspect: CGSize) throws -> CGSize {
        let height = Int((Double(width) * Double(aspect.height) / Double(aspect.width)).rounded())
        guard width >= 1, width <= maxPixels, height >= 1, height <= maxPixels else {
            throw ToolError("INVALID_SIZE", "\(width)×\(height) px: both sides must be between 1 and \(maxPixels)")
        }
        return CGSize(width: width, height: height)
    }

    /// Resolves an output path: absolute, `~`, or relative to the server's
    /// working directory. Its parent must exist.
    static func outputURL(_ path: String, workingDirectory: URL) throws -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        let url = (expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded)
                   : workingDirectory.appendingPathComponent(expanded)).standardizedFileURL
        var isDirectory: ObjCBool = false
        let parent = url.deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: parent.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw ToolError("PARENT_NOT_FOUND", "the parent directory \(parent.path) does not exist")
        }
        return url
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
        else { throw ToolError("WRITE_FAILED", "cannot create \(url.path)") }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw ToolError("WRITE_FAILED", "cannot write \(url.path)")
        }
    }

    /// Publishes `destination` built by `fill` in a temporary sibling.
    static func publish(_ destination: URL, overwrite: Bool, directory: Bool,
                        fill: (URL) throws -> Void) throws {
        let manager = FileManager.default
        if manager.fileExists(atPath: destination.path), !overwrite {
            throw ToolError("OUTPUT_EXISTS", "\(destination.path) already exists — pass overwrite: true to replace it")
        }
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).deckperfect-\(UUID().uuidString)")
        if directory { try manager.createDirectory(at: temporary, withIntermediateDirectories: false) }
        do {
            try fill(temporary)
            if manager.fileExists(atPath: destination.path) {
                _ = try manager.replaceItemAt(destination, withItemAt: temporary)
            } else {
                try manager.moveItem(at: temporary, to: destination)
            }
        } catch {
            try? manager.removeItem(at: temporary)
            throw error
        }
    }

    /// The frames of the PNG export: `(slide index, build step)` in
    /// presentation order.
    static func frames(of deck: SlideDeck, slides: [Int], allBuilds: Bool) -> [(slide: Int, step: Int)] {
        slides.flatMap { index -> [(slide: Int, step: Int)] in
            let count = deck.slides[index].buildStepCount
            return allBuilds ? (0..<count).map { (index, $0) } : [(index, count - 1)]
        }
    }

    static func fileName(slide: Int, step: Int?, padded: Bool = true) -> String {
        let number = padded ? String(format: "%03d", slide + 1) : String(slide + 1)
        return "slide-\(number)" + (step.map { "-build-\($0 + 1)" } ?? "") + ".png"
    }

    /// Renders PNG frames into a directory and returns the file names in order.
    static func renderPNGs(_ context: DeckContext, frames: [(slide: Int, step: Int)], pixelWidth: Int,
                           names: [String], into directory: URL) throws -> (names: [String], size: CGSize) {
        let size = try pixelSize(width: pixelWidth, aspect: context.deck.options.aspectRatio.size)
        let rasterizer = SlideRasterizer(deck: context.deck, resolver: context.resolver,
                                         images: context.images, forceAutoscale: false)
        for (frame, name) in zip(frames, names) {
            guard let image = rasterizer.image(slideIndex: frame.slide, step: frame.step, pixelSize: size) else {
                throw ToolError("RENDER_FAILED", "slide \(frame.slide + 1) could not be rasterised")
            }
            try writePNG(image, to: directory.appendingPathComponent(name))
            // Each frame is written once: the bitmaps need not stay in memory.
            rasterizer.dropRaster(outside: frame.slide...frame.slide)
        }
        return (names, size)
    }

    /// A one-slide-per-page vector PDF of the frames: the deck rebuilt with the
    /// selected slides, every build step a page of its own with `builds: all`.
    static func renderPDF(_ context: DeckContext, frames: [(slide: Int, step: Int)], to url: URL) throws -> RenderReport {
        let deck = context.deck
        let slides = frames.map { deck.slides[$0.slide].atBuildStep($0.step) }
        let subset = SlideDeck(slides: slides, options: deck.options, baseURL: deck.baseURL,
                               warnings: deck.warnings, presentationWarnings: deck.presentationWarnings)
        var options = PDFRenderer.Options()
        // `3/15` stays `3/15` on every build page of slide 3.
        options.totalSlides = deck.slides.count
        let renderer = PDFRenderer(deck: subset, resolver: context.resolver, images: context.images,
                                   options: options)
        return try renderer.render(to: url)
    }
}
