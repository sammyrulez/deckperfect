import Foundation
import CoreGraphics
import ImageIO
import CoreImage

/// Loads and transforms the images referenced by the Markdown.
public final class ImageLoader {
    public struct Report {
        public var missing: [String] = []
        public var unsupported: [String] = []
    }

    public private(set) var report = Report()
    private var cache: [String: CGImage] = [:]
    private var processed: [ProcessedKey: CGImage] = [:]
    public let baseURL: URL
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    public init(baseURL: URL) {
        self.baseURL = baseURL
    }

    public func image(for ref: ImageRef) -> CGImage? {
        if let cached = cache[ref.url] { return cached }
        guard let url = resolve(ref.url) else {
            report.missing.append(ref.url)
            return nil
        }
        // ImageIO cannot read SVG: `SVGImage` composes it and it is rasterised here.
        if url.pathExtension.lowercased() == "svg" {
            guard let raster = ImageLoader.rasterize(svgAt: url) else {
                report.unsupported.append(ref.url)
                return nil
            }
            cache[ref.url] = raster
            return raster
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            report.unsupported.append(ref.url)
            return nil
        }
        cache[ref.url] = image
        return image
    }

    /// Rasterises an SVG at a resolution generous enough for a 16:9 slide at 2×.
    ///
    /// Vector would be better, but the image goes through filters, crops and
    /// corner radii that work on bitmaps: at this density the difference is
    /// invisible, and the rest of the path stays a single one.
    public static func rasterize(svgAt url: URL, longSide: CGFloat = 2560) -> CGImage? {
        guard let svg = SVGImage(contentsOf: url) else { return nil }
        let aspect = svg.aspectRatio
        let size = aspect >= 1
            ? CGSize(width: longSide, height: (longSide / aspect).rounded())
            : CGSize(width: (longSide * aspect).rounded(), height: longSide)
        guard size.width >= 1, size.height >= 1,
              let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        svg.draw(in: ctx, rect: CGRect(origin: .zero, size: size),
                 color: CGColor(gray: 0, alpha: 1))
        return ctx.makeImage()
    }

    private func resolve(_ path: String) -> URL? {
        if path.hasPrefix("http://") || path.hasPrefix("https://") {
            // Remote downloads are out of scope for the CLI: no network.
            report.unsupported.append(path)
            return nil
        }
        let expanded = (path as NSString).expandingTildeInPath
        let candidate = expanded.hasPrefix("/")
            ? URL(fileURLWithPath: expanded)
            : baseURL.appendingPathComponent(expanded)
        return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
    }

    /// Applies the theme filter and the modifiers from the alt text.
    ///
    /// `targetHeight` is the height the image will be drawn at on the slide: it
    /// is what computes the `effectScaleFactor`, which makes blur, pixels and
    /// halftone independent of the resolution of the photo.
    public func process(_ image: CGImage, filter: ThemeImageFilter?,
                        modifiers: ImageModifiers, targetHeight: CGFloat) -> CGImage {
        // Even without filters a photo much larger than its frame must be
        // resampled, or it lands in the PDF at the resolution it was shot at.
        let oversampled = ThemeImageFilter.effectScaleFactor(
            imageHeight: CGFloat(image.height), targetHeight: targetHeight)
            > Self.maximumOversampling
        guard filter != nil || !modifiers.isEmpty || oversampled else { return image }
        let key = ProcessedKey(pointer: UInt(bitPattern: ObjectIdentifier(image).hashValue),
                               filter: filter?.identifier.rawValue ?? "",
                               modifiers: modifiers,
                               bucket: Int(targetHeight.rounded()))
        if let cached = processed[key] { return cached }

        let input = CIImage(cgImage: image)
        let factor = ThemeImageFilter.effectScaleFactor(imageHeight: input.extent.height,
                                                        targetHeight: targetHeight)
        var output = input
        if !modifiers.isEmpty {
            output = modifiers.apply(to: output, effectScaleFactor: factor)
        }
        if let filter {
            output = filter.apply(to: output, effectScaleFactor: factor)
        }
        // A filtered copy is embedded in the PDF as a bitmap: keeping it at the
        // original resolution bloats the file without adding visible detail.
        var rect = input.extent
        if factor > Self.maximumOversampling {
            let ratio = Self.maximumOversampling / factor
            output = output.applyingFilter("CILanczosScaleTransform", parameters: [
                kCIInputScaleKey: ratio, kCIInputAspectRatioKey: 1.0,
            ])
            rect = output.extent
        }
        guard let raw = ciContext.createCGImage(output, from: rect) else { return image }
        // Opacity is judged on the original: `createCGImage` always returns a
        // buffer with an alpha channel, even when it serves no purpose.
        let result = ImageLoader.isOpaque(image)
            ? ImageLoader.compressed(raw) : raw
        processed[key] = result
        return result
    }

    /// Re-encodes an opaque bitmap as JPEG before embedding it in the PDF.
    ///
    /// CoreGraphics embeds a `CGImage` built in memory as a losslessly compressed
    /// bitmap: on a photograph that weighs an order of magnitude more than a
    /// JPEG at the same visual quality. An image with an alpha channel is left
    /// alone: JPEG does not preserve it.
    private static func isOpaque(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return true
        default: return false
        }
    }

    private static func compressed(_ image: CGImage) -> CGImage {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, "public.jpeg" as CFString, 1, nil) else { return image }
        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationLossyCompressionQuality: 0.86,
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination),
              let provider = CGDataProvider(data: data as CFData),
              let jpeg = CGImage(jpegDataProviderSource: provider, decode: nil,
                                 shouldInterpolate: true, intent: .defaultIntent)
        else { return image }
        return jpeg
    }

    /// How many times the drawing size may be exceeded before resampling:
    /// 2× covers double-density screens and print.
    private static let maximumOversampling: CGFloat = 2

    private struct ProcessedKey: Hashable {
        var pointer: UInt
        var filter: String
        var modifiers: ImageModifiers
        var bucket: Int
    }
}
