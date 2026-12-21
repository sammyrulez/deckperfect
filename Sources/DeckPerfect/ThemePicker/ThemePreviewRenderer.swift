import Foundation
import CoreGraphics

/// A theme the picker offers, with the name a `theme:` directive uses for it.
public struct ThemeChoice {
    public var id: String
    /// What goes after `theme:`. The label shown is built from it, so that
    /// what the user picks is exactly what is written.
    public var directiveName: String
    public var document: ThemeDocument

    public init(id: String, directiveName: String, document: ThemeDocument) {
        self.id = id
        self.directiveName = directiveName
        self.document = document
    }

    /// The bundled themes, in the order of `BuiltInThemes.names`.
    public static func bundled() -> [ThemeChoice] {
        BuiltInThemes.names.compactMap { id in
            guard let document = try? BuiltInThemes.theme(named: id) else { return nil }
            return ThemeChoice(id: id, directiveName: document.name, document: document)
        }
    }

    /// "Folio 3": `variant` is 1-based, as in `theme: Folio, 3`.
    public func label(variant: Int) -> String { "\(directiveName) \(variant)" }
}

/// Renders slides of one deck in any theme and variant, through the same
/// layout and drawing code as the PDF and the projector. The deck's own
/// `theme:` directive is ignored: the point is to see the others.
public final class ThemePreviewRenderer {
    private struct Combination: Hashable {
        let theme: String
        let variant: Int
    }

    private struct Key: Hashable {
        let combination: Combination
        let slide: Int
        let width: Int
    }

    private let deck: SlideDeck
    private let images: ImageLoader
    private var rasterizers: [Combination: SlideRasterizer] = [:]
    private var cache: [Key: CGImage] = [:]
    private var problems: [Combination: [String]] = [:]

    public init(deck: SlideDeck, images: ImageLoader) {
        self.deck = deck
        self.images = images
    }

    /// Height over width of the deck's slides.
    public var aspect: CGFloat {
        let size = deck.options.aspectRatio.size
        return size.height / size.width
    }

    /// The slide at its last build step, `pixelWidth` wide.
    public func image(_ theme: ThemeChoice, variantIndex: Int, slideIndex: Int, pixelWidth: Int) -> CGImage? {
        guard deck.slides.indices.contains(slideIndex), pixelWidth > 0 else { return nil }
        let combination = Combination(theme: theme.id, variant: variantIndex)
        let key = Key(combination: combination, slide: slideIndex, width: pixelWidth)
        if let cached = cache[key] { return cached }

        let rasterizer = rasterizers[combination] ?? {
            let made = SlideRasterizer(deck: deck,
                                       resolver: StylesheetResolver(theme: theme.document,
                                                                    variantIndex: variantIndex),
                                       images: images, forceAutoscale: false)
            rasterizers[combination] = made
            return made
        }()

        // Fonts are resolved while laying out, and the resolver remembers a
        // missing font only once: starting it afresh makes what it reports
        // belong to this combination alone.
        FontResolver.shared.reset()
        let step = max(deck.slides[slideIndex].buildStepCount - 1, 0)
        let layout = rasterizer.layout(slideIndex: slideIndex, step: step)
        var notes = problems[combination] ?? []
        func note(_ text: String) { if !notes.contains(text) { notes.append(text) } }
        if layout.overflow > 1 { note("slide \(slideIndex + 1): content overflows") }
        for resolution in FontResolver.shared.resolutions.values.sorted(by: { $0.requested < $1.requested }) {
            note("font not installed: \(resolution.requested) → \(resolution.resolved)")
        }
        problems[combination] = notes

        let height = Int((CGFloat(pixelWidth) * aspect).rounded())
        guard let image = rasterizer.image(slideIndex: slideIndex, step: step,
                                           pixelSize: CGSize(width: pixelWidth, height: height)) else { return nil }
        cache[key] = image
        return image
    }

    /// The preview if it was already rendered, without rendering it.
    public func cachedImage(_ theme: ThemeChoice, variantIndex: Int, slideIndex: Int, pixelWidth: Int) -> CGImage? {
        cache[Key(combination: Combination(theme: theme.id, variant: variantIndex), slide: slideIndex,
                  width: pixelWidth)]
    }

    /// What went wrong while rendering this combination so far.
    public func warnings(_ theme: ThemeChoice, variantIndex: Int) -> [String] {
        problems[Combination(theme: theme.id, variant: variantIndex)] ?? []
    }
}
