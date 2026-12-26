import Foundation

/// Facade: from a Markdown file to a PDF.
public struct DeckPerfect {

    public struct Configuration {
        public var themeName: String?
        public var themeFile: URL?
        public var variantIndex: Int?
        public var aspectRatio: AspectRatio?
        public var includePresenterNotes = false
        public var forceAutoscale = false
        public var debugFrames = false
        public var fontSubstitutions: [String: String] = [:]
        /// When false, missing fonts go straight to the system font without
        /// passing through `OpenFontCatalog`.
        public var usesOpenFontCatalog = true
        public init() {}
    }

    /// What it takes to draw, to PDF or on screen: the parsed deck and the two
    /// resources built on top of its theme.
    private struct Preparation {
        let deck: SlideDeck
        let resolver: StylesheetResolver
        let images: ImageLoader
    }

    /// Parsing, theme, variant and fonts: the preparation that `render` and
    /// `present` must do the same way, so that the screen shows what the PDF shows.
    private static func prepare(markdownAt input: URL,
                                configuration: Configuration) throws -> Preparation {
        // A `.textbundle` is read through its `text.md`; its assets are next to it.
        let file = TextBundle.markdownFile(for: input)
        let source = try String(contentsOf: file, encoding: .utf8)
        let baseURL = file.deletingLastPathComponent()

        var deck = DeckParser().parse(source, baseURL: baseURL)
        if let ratio = configuration.aspectRatio { deck.options.aspectRatio = ratio }

        let resolver = try stylesheetResolver(for: deck, configuration: configuration)

        FontResolver.shared.reset()
        FontResolver.shared.substitutions = configuration.fontSubstitutions
        FontResolver.shared.usesOpenFontCatalog = configuration.usesOpenFontCatalog

        return Preparation(deck: deck, resolver: resolver,
                           images: ImageLoader(baseURL: baseURL))
    }

    /// The theme and variant a deck is drawn with. The command line (`-t`,
    /// `--theme-file`, `-v`) wins over the deck's `theme: Name, n`, whose number
    /// is 1-based like the swatches in the picker.
    public static func stylesheetResolver(for deck: SlideDeck,
                                          configuration: Configuration) throws -> StylesheetResolver {
        let theme: ThemeDocument
        if let file = configuration.themeFile {
            theme = try ThemeLoader().load(contentsOf: file)
        } else {
            theme = try BuiltInThemes.theme(named: configuration.themeName ?? deck.options.themeName)
        }

        let variant = configuration.variantIndex
            ?? deck.options.themeVariant.map { max($0 - 1, 0) }
            ?? 0
        return StylesheetResolver(theme: theme, variantIndex: variant)
    }

    public static func render(markdownAt input: URL, to output: URL,
                              configuration: Configuration = Configuration()) throws -> RenderReport {
        let p = try prepare(markdownAt: input, configuration: configuration)
        let deck = p.deck

        var renderOptions = PDFRenderer.Options()
        renderOptions.includePresenterNotes = configuration.includePresenterNotes
        renderOptions.forceAutoscale = configuration.forceAutoscale
        renderOptions.debugFrames = configuration.debugFrames

        let renderer = PDFRenderer(deck: deck, resolver: p.resolver,
                                   images: p.images, options: renderOptions)
        var report = try renderer.render(to: output)
        report.warnings.insert(contentsOf: deck.warnings.map { RenderWarning(slideIndex: nil, message: $0) },
                               at: 0)
        report.warnings.insert(contentsOf: DeckPerfect.engineWarnings(for: deck), at: 0)
        return report
    }

    /// The files `--watch` listens to: the Markdown (a `.textbundle`'s
    /// `text.md`) and the datasets of its charts. A deck that cannot be read
    /// right now still gives its Markdown file, so the watch carries on and
    /// hears it being fixed.
    public static func sourceFiles(markdownAt input: URL) -> [URL] {
        let file = TextBundle.markdownFile(for: input)
        let deck = (try? String(contentsOf: file, encoding: .utf8))
            .map { DeckParser().parse($0, baseURL: file.deletingLastPathComponent()) }
        return DeckSources.files(markdown: file, deck: deck)
    }

    /// Presents the deck on screen. Does not return until the user quits with `esc`.
    /// Document and engine warnings go to `stderr` before the windows open;
    /// the layout ones are printed by `PresenterApp`.
    ///
    /// With `watch`, every save of the Markdown reads the deck again and the
    /// screens show the new version, at the same position.
    public static func present(markdownAt input: URL, configuration: Configuration,
                               projectorDisplay: Int?, notesDisplay: Int?,
                               defaultTransition: SlideTransition = .none,
                               control: Bool = false, watch: Bool = false) throws {
        let p = try prepare(markdownAt: input, configuration: configuration)
        // An empty deck is refused here, before `PresenterApp` asks which
        // display to use and then opens nothing at all.
        guard !p.deck.slides.isEmpty else { throw PresenterError.emptyDeck }

        reportDocumentWarnings(for: p.deck)

        let reload: PresenterReload? = watch ? PresenterReload(
            file: TextBundle.markdownFile(for: input),
            read: {
                let again = try prepare(markdownAt: input, configuration: configuration)
                if !again.deck.slides.isEmpty { reportDocumentWarnings(for: again.deck) }
                return (again.deck, again.resolver, again.images)
            }) : nil

        try PresenterApp.run(deck: p.deck, resolver: p.resolver, images: p.images,
                             forceAutoscale: configuration.forceAutoscale,
                             projectorFlag: projectorDisplay, notesFlag: notesDisplay,
                             defaultTransition: defaultTransition, control: control,
                             reload: reload)
    }

    /// Engine and document warnings, on `stderr`: same order as the PDF path,
    /// engines first, then the document.
    private static func reportDocumentWarnings(for deck: SlideDeck) {
        let warnings = DeckPerfect.engineWarnings(for: deck)
            + (deck.warnings + deck.presentationWarnings)
                .map { RenderWarning(slideIndex: nil, message: $0) }
        for warning in warnings {
            let where_ = warning.slideIndex.map { "slide \($0): " } ?? ""
            FileHandle.standardError.write(Data("warning: \(where_)\(warning.message)\n".utf8))
        }
    }

    /// Reports the engines this deck would need and cannot find, and the
    /// highlight.js themes it asks for that do not exist. Without this they
    /// would go missing silently: the fallback is legible, and the absence
    /// would pass unnoticed.
    public static func engineWarnings(for deck: SlideDeck) -> [RenderWarning] {
        var out: [RenderWarning] = []
        var usesMath = false
        var usesMermaid = false
        var usesPlot = false
        var frames: Set<String> = []
        var languages: Set<String> = []

        for slide in deck.slides {
            if let name = slide.options.codeFrame?.themeName { frames.insert(name) }
            for block in slide.foreground {
                switch block {
                case .math: usesMath = true
                case .mermaid: usesMermaid = true
                case .plot: usesPlot = true
                case .qr(let code):
                    // The slide shows the error tile; the warning makes
                    // `--strict` fail, since a code that is not there cannot
                    // be scanned.
                    do {
                        _ = try QRCode.validate(code.definition)
                    } catch {
                        let reason = (error as? QRCodeError)?.description ?? "\(error)"
                        out.append(RenderWarning(slideIndex: slide.index,
                                                 message: "QR code not generated: \(reason)"))
                    }
                case .code(let code): if let language = code.language { languages.insert(language) }
                default: break
                }
                for group in block.inlines where group.contains(where: {
                    if case .math = $0 { return true } else { return false }
                }) {
                    _ = group
                    usesMath = true
                }
            }
        }

        if usesMath, let reason = MathEngine.shared.unavailableReason {
            out.append(RenderWarning(slideIndex: nil, message: reason))
        }
        if usesMermaid {
            if let reason = MermaidEngine.shared.unavailableReason {
                out.append(RenderWarning(slideIndex: nil, message: reason))
            } else if let error = MermaidEngine.shared.lastError {
                out.append(RenderWarning(
                    slideIndex: nil,
                    message: "mermaid rejected a diagram: \(error)"))
            }
        }
        if usesPlot {
            if let reason = PlotEngine.shared.unavailableReason {
                out.append(RenderWarning(slideIndex: nil, message: reason))
            } else {
                // Every failing chart, not only the last: each one shows a
                // diagnostic figure on its slide, and each one is reported.
                for error in PlotEngine.shared.errors {
                    out.append(RenderWarning(slideIndex: nil, message: "chart: \(error)"))
                }
            }
        }
        if !languages.isEmpty, let reason = HighlightEngine.shared.unavailableReason {
            out.append(RenderWarning(slideIndex: nil, message: reason))
        }
        for name in frames.sorted() where HighlightTheme.named(name) == nil {
            let available = HighlightTheme.availableNames
            out.append(RenderWarning(
                slideIndex: nil,
                message: available.isEmpty
                    ? EngineResources.missingMessage(.highlightStyles,
                                                     feature: "code-background: …(\(name))")
                    : "unknown highlight.js theme: «\(name)» — there are"
                        + " \(available.count) available, for example \(available.prefix(4).joined(separator: ", "))"))
        }
        return out
    }
}
