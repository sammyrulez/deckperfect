import Foundation

/// Splits the document into slides, extracts the directives and builds the `SlideDeck`.
public struct DeckParser {
    private let commands = CommandParser()

    static let columnMarker = "\u{1}deckperfect-column"
    static let endColumnsMarker = "\u{1}deckperfect-end-columns"
    /// Followed by the raw value of the directive: `all` and `none` must be told
    /// apart from no directive at all, so the conversion happens in `BlockParser`.
    static let codeHighlightMarker = "\u{1}deckperfect-code-highlight:"

    public init() {}

    public func parse(_ source: String, baseURL: URL) -> SlideDeck {
        var deckOptions = DeckOptions()
        var deckSlideOptions = SlideOptions()

        var warnings: [String] = []
        var presentationWarnings: [String] = []
        let allLines = DeckParser.strippingComments(source).components(separatedBy: .newlines)
        var cursor = 0

        // --- 1. Leading metadata: `key: value` for as long as the lines fit, and at
        // most one YAML frontmatter block among them. The plain commands are held
        // aside and applied after the YAML ones: the plain spelling wins, whether
        // it comes before or after the block (Deckset, "YAML frontmatter").
        var preamble = DeckPreamble()
        var sawMetadata = false
        var sawFrontmatter = false
        var yamlCommands: [CommandParser.Command] = []
        var plainCommands: [CommandParser.Command] = []
        preamble: while cursor < allLines.count {
            let line = allLines[cursor]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if sawMetadata { cursor += 1; continue }
                break
            }
            if !sawFrontmatter, DeckParser.isFrontmatterDelimiter(line) {
                switch frontmatter(in: allLines, opening: cursor) {
                case .settings(let settings, let closing, let notes):
                    yamlCommands = settings
                    warnings += notes
                    preamble.frontmatter = cursor...closing
                    preamble.yamlThemeLines = (cursor + 1..<closing).filter {
                        DeckParser.isThemeKey(allLines[$0])
                    }
                    sawFrontmatter = true
                    sawMetadata = true
                    cursor = closing + 1
                    continue preamble
                case .content(let warning):
                    // Not frontmatter: the `---` is a slide separator, as it always was.
                    if let warning { warnings.append(warning) }
                    break preamble
                }
            }
            guard let command = commands.documentCommand(in: trimmed) else {
                guard let unknown = commands.unknownDocumentCommandKey(in: trimmed) else { break }
                warnings.append("unknown document directive: «\(unknown)» — line ignored"
                    + " (if it is text, put a blank line before it)")
                sawMetadata = true
                cursor += 1
                continue
            }
            plainCommands.append(command)
            if command.key == "theme" { preamble.plainThemeLines.append(cursor) }
            sawMetadata = true
            cursor += 1
        }
        preamble.end = cursor
        for command in yamlCommands + plainCommands {
            apply(command, deck: &deckOptions, slide: &deckSlideOptions, warnings: &warnings,
                  presentationWarnings: &presentationWarnings)
        }

        // --- 2. Splitting into slides
        let body = Array(allLines[cursor...])
        var rawSlides: [[String]] = [[]]
        var insideFence = false

        for line in body {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { insideFence.toggle() }

            if !insideFence, isSlideSeparator(trimmed) {
                rawSlides.append([])
                continue
            }
            if !insideFence, !deckOptions.headersAsSlideDividers.isEmpty,
               let level = headerLevel(trimmed),
               deckOptions.headersAsSlideDividers.contains(level),
               rawSlides[rawSlides.count - 1].contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                rawSlides.append([line])
                continue
            }
            rawSlides[rawSlides.count - 1].append(line)
        }

        // --- 3. Every block becomes a slide
        var slides: [Slide] = []
        for raw in rawSlides {
            var slideOptions = deckSlideOptions
            var contentLines: [String] = []

            for line in raw {
                if let command = commands.slideCommand(in: line) {
                    // `column` and `end-columns` are positional: they stay in the
                    // flow as markers, they are not options.
                    if command.key == "column" {
                        contentLines.append(DeckParser.columnMarker)
                        continue
                    }
                    if command.key == "end-columns" || command.key == "endcolumns" {
                        contentLines.append(DeckParser.endColumnsMarker)
                        continue
                    }
                    // `code-highlight` binds to the code block that follows it.
                    if command.key == "code-highlight" {
                        contentLines.append(DeckParser.codeHighlightMarker + command.value)
                        continue
                    }
                    var deckScratch = deckOptions
                    apply(command, deck: &deckScratch, slide: &slideOptions,
                          warnings: &warnings,
                          presentationWarnings: &presentationWarnings, slideScoped: true)
                    continue
                }
                contentLines.append(line)
            }

            let text = contentLines.joined(separator: "\n")
            // The `code-highlight` marker is text only to the parser: a slide
            // holding nothing but directives stays empty and is not rendered.
            let hasContent = contentLines.contains { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                return !trimmed.isEmpty && !trimmed.hasPrefix(DeckParser.codeHighlightMarker)
            }
            if !hasContent { continue }

            let blockParser = BlockParser(
                treatParagraphsAsPresenterNotes: deckOptions.paragraphsAsPresenterNotes,
                defaultCodeLanguage: slideOptions.defaultCodeLanguage,
                fitHeaderLevels: deckOptions.fitHeaderLevels)
            let parsed = blockParser.parseSlide(text)
            // Every directive on the slide, bound to a block or not, also counts
            // as a slide option: the last one wins and applies to the code blocks
            // that have no sequence of their own. This has always been the
            // behaviour, and it keeps the PDF of existing decks unchanged.
            for value in parsed.highlightDirectives {
                slideOptions.codeHighlightLines = commands.lineRanges(value)
            }
            let blocks = parsed.blocks
            slides.append(makeSlide(from: blocks, options: slideOptions, deck: deckOptions))
        }

        for i in slides.indices { slides[i].index = i + 1 }
        var deck = SlideDeck(slides: slides, options: deckOptions, baseURL: baseURL,
                             warnings: warnings, presentationWarnings: presentationWarnings)
        deck.preamble = preamble
        return deck
    }

    /// A top-level `theme:` key of the frontmatter: from the first column, any case.
    static func isThemeKey(_ line: String) -> Bool {
        guard line.lowercased().hasPrefix("theme") else { return false }
        return line.dropFirst(5).drop { $0 == " " }.first == ":"
    }

    // MARK: - YAML frontmatter

    enum Frontmatter {
        /// The block is frontmatter: the recognised settings as commands, the index
        /// of the closing `---`, and the warnings about settings it had to skip.
        case settings([CommandParser.Command], closing: Int, warnings: [String])
        /// The block stays in the deck as slide content, with a warning when it was
        /// most likely meant as frontmatter.
        case content(warning: String?)
    }

    /// The delimiter of the frontmatter is exactly `---`, from the first column,
    /// trailing spaces allowed. Other separators (`- - -`, `-----`) only separate.
    static func isFrontmatterDelimiter(_ line: String) -> Bool {
        line.hasPrefix("---") && line.trimmingCharacters(in: .whitespaces) == "---"
    }

    /// Reads the block that opens at `opening` (a `---` line in the preamble).
    ///
    /// It is frontmatter only if a closing `---` exists and the lines between are a
    /// YAML mapping. Anything else — a heading (a YAML comment, so an empty
    /// document), a paragraph (a scalar), a list (a sequence), malformed YAML —
    /// leaves the `---` a slide separator, which is what it was before frontmatter
    /// existed, and what Deckset prescribes: never discard what might be content.
    func frontmatter(in lines: [String], opening: Int) -> Frontmatter {
        guard let closing = lines.indices.dropFirst(opening + 1)
                .first(where: { DeckParser.isFrontmatterDelimiter(lines[$0]) }) else {
            return .content(warning: nil)
        }
        let block = Array(lines[(opening + 1)..<closing])

        let node: YAMLNode
        do {
            node = try YAMLSubset.parse(block.joined(separator: "\n"))
        } catch {
            guard DeckParser.namesASetting(block) else { return .content(warning: nil) }
            let detail = (error as? YAMLError).map { "line \(opening + 1 + $0.line): \($0.message)" }
                ?? "\(error)"
            return .content(warning: "malformed YAML frontmatter (\(detail))"
                + " — the block is kept as slide content")
        }
        guard case .mapping(let entries) = node else { return .content(warning: nil) }

        var settings: [CommandParser.Command] = []
        var notes: [String] = []
        for entry in entries {
            let key = entry.key.trimmingCharacters(in: .whitespaces).lowercased()
            // Note properties (`tags`, `aliases`, anything custom) share the block
            // with the settings: what the engine does not know is not ours.
            guard DeckDirectives.isKnown(key) else { continue }
            switch entry.value {
            case .scalar(let text):
                settings.append(.init(key: key, value: text.trimmingCharacters(in: .whitespacesAndNewlines)))
            case .null:
                // `slidenumbers:` with nothing after it, as in the plain preamble.
                settings.append(.init(key: key, value: ""))
            case .sequence:
                notes.append("frontmatter setting «\(key)» is a list, not a value — ignored")
            case .mapping:
                notes.append("frontmatter setting «\(key)» is a mapping, not a value — ignored")
            }
        }
        return .settings(settings, closing: closing, warnings: notes)
    }

    /// Whether a block that failed to parse was meant as frontmatter: one of its
    /// lines starts, in the first column, with a setting the engine knows. A slide
    /// that merely opens with `Note: …` after a separator gets no warning.
    static func namesASetting(_ block: [String]) -> Bool {
        block.contains { line in
            guard let colon = line.firstIndex(of: ":") else { return false }
            let key = line[..<colon]
            guard !key.isEmpty, !key.contains(" ") else { return false }
            return DeckDirectives.isKnown(key.lowercased())
        }
    }

    // MARK: - HTML comments

    /// Strips `<!-- … -->`. It is the documented way of keeping material in the
    /// file that must not be presented; inside a code block it is left alone.
    static func strippingComments(_ source: String) -> String {
        guard source.contains("<!--") else { return source }
        var out: [String] = []
        var insideFence = false
        var insideComment = false

        for line in source.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !insideComment, trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                insideFence.toggle()
                out.append(line)
                continue
            }
            if insideFence { out.append(line); continue }

            var rest = Substring(line)
            var kept = ""
            while !rest.isEmpty {
                if insideComment {
                    guard let close = rest.range(of: "-->") else { rest = ""; break }
                    rest = rest[close.upperBound...]
                    insideComment = false
                } else {
                    guard let open = rest.range(of: "<!--") else {
                        kept += rest
                        rest = ""
                        break
                    }
                    kept += rest[..<open.lowerBound]
                    rest = rest[open.upperBound...]
                    insideComment = true
                }
            }
            out.append(kept)
        }
        return out.joined(separator: "\n")
    }

    // MARK: - Building the slide

    private func makeSlide(from blocks: [Block], options: SlideOptions, deck: DeckOptions) -> Slide {
        var slide = Slide(options: options)
        var inColumns = false

        for block in blocks {
            switch block {
            case .image(let ref):
                switch ref.placement {
                case .background: slide.backgroundImages.append(ref)
                case .left, .right: slide.splitImages.append(ref)
                case .inline:
                    inColumns ? slide.appendToColumn(block) : slide.appendFull(block)
                }
            case .footnote(let note):
                slide.footnotes.append(note)
            case .presenterNote(let content):
                slide.presenterNotes.append(content)
            case .columnBreak:
                slide.openColumn()
                inColumns = true
            case .endColumns:
                slide.closeColumns()
                inColumns = false
            case .code(var code):
                if code.highlightSteps.isEmpty, !options.codeHighlightLines.isEmpty {
                    code.highlightedLines = options.codeHighlightLines
                }
                let wrapped = Block.code(code)
                inColumns ? slide.appendToColumn(wrapped) : slide.appendFull(wrapped)
            default:
                inColumns ? slide.appendToColumn(block) : slide.appendFull(block)
            }
        }

        if slide.backgroundImages.isEmpty, let global = deck.backgroundImage {
            slide.backgroundImages.append(global)
        }
        slide.pruneEmptyGroups()
        return slide
    }

    private func isSlideSeparator(_ line: String) -> Bool {
        let stripped = line.replacingOccurrences(of: " ", with: "")
        return stripped.count >= 3 && stripped.allSatisfy { $0 == "-" }
    }

    private func headerLevel(_ line: String) -> Int? {
        guard line.hasPrefix("#") else { return nil }
        let level = line.prefix { $0 == "#" }.count
        return level <= 6 ? level : nil
    }

    // MARK: - Applying the directives

    private func apply(_ command: CommandParser.Command,
                       deck: inout DeckOptions,
                       slide: inout SlideOptions,
                       warnings: inout [String],
                       presentationWarnings: inout [String],
                       slideScoped: Bool = false) {
        let value = command.value
        switch command.key {
        case "theme":
            let parts = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            deck.themeName = parts.first
            if parts.count > 1 { deck.themeVariant = Int(parts[1]) }
        case "title": deck.title = value
        case "language": deck.language = value
        case "aspect-ratio":
            if let ratio = AspectRatio(rawValue: value) { deck.aspectRatio = ratio }
        case "slide-dividers":
            deck.headersAsSlideDividers = Array(commands.headerLevels(value)).sorted()
        case "fit-header":
            deck.fitHeaderLevels = commands.headerLevels(value)
        case "paragraphs-as-presenter-notes":
            deck.paragraphsAsPresenterNotes = commands.boolean(value)
        case "background-image":
            deck.backgroundImage = ImageRef(url: value, alt: "")
        case "image-corner-radius":
            deck.imageCornerRadius = Double(value.replacingOccurrences(of: "px", with: ""))

        case "autoscale": slide.autoscale = commands.boolean(value)
        case "uniform-column-scaling": slide.uniformColumnScaling = commands.boolean(value)
        case "build-lists", "build-list": slide.buildLists = commands.boolean(value)
        case "slidenumbers", "slide-numbers", "slidenumber", "slide-number":
            slide.displaySlideNumber = commands.boolean(value)
        case "slide-count", "numberofslides", "number-of-slides":
            slide.displaySlideCount = commands.boolean(value)
        case "hide-footer": slide.hideFooter = commands.boolean(value)
        case "footer": slide.footerText = value
        case "background-color": slide.backgroundColor = ColorValue(value)
        case "text": slide.textColor = firstColor(in: value)
        case "header": slide.headerColor = firstColor(in: value)
        case "header-vertical-alignment":
            slide.headerVerticalAlignment = VerticalAlignment(rawValue: value.lowercased())
        case "code": slide.codeBackground = nil  // code text colour is handled by the theme
        case "code-highlight": slide.codeHighlightLines = commands.lineRanges(value)
        case "graph":
            let graph = GraphOptions(declaration: value)
            if !graph.isEmpty { slide.graph = graph }
        case "plot-graph", "chart-graph":
            let graph = GraphOptions(declaration: value)
            if !graph.isEmpty { slide.plotGraph = graph }
        case "code-background":
            // `box(theme)` / `window(theme)` / `plain`, or a flat colour.
            if let frame = CodeFrameStyle(declaration: value) {
                slide.codeFrame = frame
                if case .plain = frame { slide.codeBackground = nil }
            } else {
                slide.codeBackground = firstColor(in: value)
            }
        case "default-code-language", "code-language": slide.defaultCodeLanguage = value
        case "list":
            slide.listBulletCharacter = bulletCharacter(in: value)
        case "quote": slide.quoteColor = firstColor(in: value)
        case "link": slide.linkColor = firstColor(in: value)
        case "table-separator": slide.tableSeparatorColor = firstColor(in: value)
        case "footnote": slide.footnoteColor = firstColor(in: value)
        case "slide-transition":
            // It has no effect in the PDF — a page has no states — but it is read
            // all the same, because `--present` is what plays it.
            let parsed = SlideTransition.parse(value)
            slide.slideTransition = parsed.transition
            if let warning = parsed.warning { presentationWarnings.append(warning) }
        default:
            break
        }
    }

    /// `[.text: #FF0000, alignment(center)]` → the first token that is a colour.
    private func firstColor(in value: String) -> ColorValue? {
        for part in value.split(separator: ",") {
            if let color = ColorValue(part.trimmingCharacters(in: .whitespaces)) { return color }
        }
        return nil
    }

    /// `[.list: bullet-character(→)]`
    private func bulletCharacter(in value: String) -> String? {
        guard let range = value.range(of: "bullet-character(") else { return nil }
        let rest = value[range.upperBound...]
        guard let close = rest.firstIndex(of: ")") else { return nil }
        return String(rest[rest.startIndex..<close])
    }
}
