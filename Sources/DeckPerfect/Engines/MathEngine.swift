import Foundation
import JavaScriptCore
import CoreGraphics

/// Turns TeX formulas into vector artwork.
///
/// MathJax is a JavaScript library: it runs inside `JSContext`, a system
/// framework — no dependency added to the package and no network. It produces
/// an SVG made of `<defs>`, `<path>` and `<use>`, which `SVGImage` can draw
/// straight into the PDF.
///
/// The bundle is not vendored: see `EngineResources`.
public final class MathEngine {
    public static let shared = MathEngine()

    private var context: JSContext?
    private var attempted = false
    private var cache: [Key: SVGImage] = [:]

    private struct Key: Hashable {
        var tex: String
        var display: Bool
    }

    private init() {}

    /// Can the engine be loaded? The first call pays for loading the bundle.
    public var isAvailable: Bool { loadedContext() != nil }

    /// Why the engine is unavailable, when it is.
    public var unavailableReason: String? {
        isAvailable ? nil
            : EngineResources.missingMessage(.mathJax, feature: "$$…$$ formulas")
    }

    /// Converts a TeX formula into its SVG.
    ///
    /// `display` tells the block formula — centred, with large operators — apart
    /// from the one inline in the text.
    public func image(for tex: String, display: Bool) -> SVGImage? {
        let key = Key(tex: tex, display: display)
        if let cached = cache[key] { return cached }
        guard let context = loadedContext() else { return nil }

        context.setObject(tex, forKeyedSubscript: "deckperfectTeX" as NSString)
        context.setObject(display, forKeyedSubscript: "deckperfectDisplay" as NSString)
        let result = context.evaluateScript("""
        (function () {
            try {
                return svg.SVGConverter.tex2svg(
                    [deckperfectTeX], false, false, false, false,
                    { display: deckperfectDisplay, em: 16, ex: 8, containerWidth: 80 * 16 },
                    {},
                    { loadPackages: ['base', 'ams', 'boldsymbol', 'color',
                                     'mhchem', 'newcommand', 'noerrors',
                                     'textmacros', 'unicode'] },
                    {})[0];
            } catch (error) {
                return 'ERROR: ' + error;
            }
        })();
        """)

        guard let markup = result?.toString(), markup.hasPrefix("<svg"),
              let data = markup.data(using: .utf8),
              let image = SVGImage(data: data) else { return nil }
        cache[key] = image
        return image
    }

    private func loadedContext() -> JSContext? {
        if attempted { return context }
        attempted = true
        guard let source = EngineResources.source(for: .mathJax),
              let fresh = JSContext() else { return nil }
        // An error inside the bundle must not land on stderr on every slide.
        fresh.exceptionHandler = { _, _ in }
        fresh.evaluateScript(source)
        guard fresh.evaluateScript("typeof svg !== 'undefined' && !!svg.SVGConverter")?
            .toBool() == true else { return nil }
        context = fresh
        return context
    }
}
