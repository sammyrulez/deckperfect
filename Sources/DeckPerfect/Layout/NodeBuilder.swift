import Foundation
import CoreGraphics
import CoreText

/// Turns the Markdown blocks into nodes laid out at a given scale.
/// It is re-run at every iteration of the autoscale.
public struct NodeBuilder {
    public let sheet: Stylesheet
    public let options: SlideOptions
    public let deck: DeckOptions
    public let images: ImageLoader
    public let layout: LayoutDescriptorsProvider

    public init(sheet: Stylesheet, options: SlideOptions, deck: DeckOptions,
                images: ImageLoader, layout: LayoutDescriptorsProvider) {
        self.sheet = sheet
        self.options = options
        self.deck = deck
        self.images = images
        self.layout = layout
    }

    public func nodes(for blocks: [Block], width: CGFloat, scale: CGFloat) -> [SlideNode] {
        let builder = AttributedBuilder(sheet: sheet, scale: scale)
        var out: [SlideNode] = []
        for block in blocks {
            out.append(contentsOf: nodes(for: block, width: width, scale: scale, builder: builder))
        }
        return out
    }

    // MARK: - One block at a time

    private func nodes(for block: Block, width: CGFloat, scale: CGFloat,
                       builder: AttributedBuilder) -> [SlideNode] {
        switch block {
        case .header(let level, let fit, let content):
            let role = StyleRole.header(min(max(level, 1), 6))
            var style = sheet.style(role)
            if let color = options.headerColor { style.color = color }
            if let forced = layout.forcedAlignment { style.alignment = forced }
            let paragraph = builder.paragraphStyle(for: style.scaled(by: scale))
            let string = builder.build(content, base: role, context: "header", paragraph: paragraph)
            applyColorOverride(options.headerColor, to: string)
            var reference = style.size * scale
            if fit { reference *= NodeBuilder.applyFit(to: string, width: width) }
            return [TextSlideNode(kind: .header(level),
                                  block: TextBlock(attributed: string, width: width),
                                  referenceFontSize: reference)]

        case .paragraph(let content):
            // A paragraph made only of anchors declares a destination and
            // nothing else: it must not take up a line.
            guard !content.isEffectivelyEmpty else { return [] }
            var style = sheet.style(.paragraph)
            if let color = options.textColor { style.color = color }
            if let forced = layout.forcedAlignment { style.alignment = forced }
            let paragraph = builder.paragraphStyle(for: style.scaled(by: scale))
            let string = builder.build(content, base: .paragraph, paragraph: paragraph)
            applyColorOverride(options.textColor, to: string)
            return [TextSlideNode(kind: .paragraph,
                                  block: TextBlock(attributed: string, width: width),
                                  referenceFontSize: style.size * scale)]

        case .math(let tex):
            return mathNodes(tex, width: width, scale: scale, builder: builder)

        case .mermaid(let graph):
            return diagramNodes(graph, engine: .mermaid, width: width, scale: scale,
                                builder: builder)

        case .plot(let graph):
            return diagramNodes(graph, engine: .plot, width: width, scale: scale,
                                builder: builder)

        case .qr(let code):
            return [qrNode(code, width: width, scale: scale, builder: builder)]

        case .list(let list):
            return [listNode(list, width: width, scale: scale, builder: builder)]

        case .code(let code):
            return [codeNode(code, width: width, scale: scale, builder: builder)]

        case .quote(let quote):
            var out: [SlideNode] = []
            var quoteStyle = sheet.style(.blockQuote)
            if let color = options.quoteColor { quoteStyle.color = color }
            if let forced = layout.forcedAlignment { quoteStyle.alignment = forced }
            let quoteParagraph = builder.paragraphStyle(for: quoteStyle.scaled(by: scale))
            let quoteString = builder.build(quote.content, base: .blockQuote, paragraph: quoteParagraph)
            applyColorOverride(options.quoteColor, to: quoteString)
            out.append(TextSlideNode(kind: .quote,
                                     block: TextBlock(attributed: quoteString, width: width),
                                     referenceFontSize: quoteStyle.size * scale))
            if let author = quote.author {
                var authorStyle = sheet.style(.quoteAuthor)
                if let forced = layout.forcedAlignment { authorStyle.alignment = forced }
                let paragraph = builder.paragraphStyle(for: authorStyle.scaled(by: scale))
                let string = NSMutableAttributedString(
                    string: sheet.quoteAuthorPrefix,
                    attributes: builder.attributes(for: authorStyle, paragraph: paragraph))
                string.append(builder.build(author, base: .quoteAuthor, paragraph: paragraph))
                out.append(TextSlideNode(kind: .quoteAuthor,
                                         block: TextBlock(attributed: string, width: width),
                                         referenceFontSize: authorStyle.size * scale))
            }
            return out

        case .table(let table):
            return [tableNode(table, width: width, scale: scale, builder: builder)]

        case .rule:
            let style = sheet.style(.paragraph)
            return [RuleSlideNode(width: width,
                                  thickness: max(1, sheet.tableSeparatorHeight * scale),
                                  color: sheet.tableSeparatorColor,
                                  referenceFontSize: style.size * scale)]

        case .image(let ref):
            return [imageNode(ref, width: width, scale: scale)]

        case .footnote(let note):
            return [footnoteNode(note, width: width, scale: scale, builder: builder)]

        case .presenterNote, .columnBreak, .endColumns:
            return []
        }
    }

    // MARK: - Lists

    private func listNode(_ list: ListBlock, width: CGFloat, scale: CGFloat,
                          builder: AttributedBuilder) -> SlideNode {
        var style = sheet.style(.listItem)
        if let color = options.textColor { style.color = color }
        if let forced = layout.forcedAlignment { style.alignment = forced }

        let bullet = options.listBulletCharacter ?? sheet.unorderedListBullet
        let out = NSMutableAttributedString()
        var counters: [Int: Int] = [:]

        for (index, item) in list.items.enumerated() {
            let levelIndent = (list.ordered
                ? sheet.leadingIndentForOrderedList
                : sheet.leadingIndentForUnorderedList) * scale
            let hanging = item.ordered
                ? (item.number >= 10 ? sheet.extendedLeadingIndentForOrderedList
                                     : sheet.leadingIndentForOrderedList) * scale
                : sheet.leadingIndentForUnorderedList * scale
            let indent = levelIndent * CGFloat(item.level)

            let marker: String
            if item.ordered {
                counters[item.level, default: 0] += 1
                for deeper in counters.keys where deeper > item.level { counters[deeper] = 0 }
                marker = "\(counters[item.level] ?? item.number)."
            } else {
                marker = bullet
            }

            let paragraph = builder.paragraphStyle(
                for: style.scaled(by: scale),
                firstLineHeadIndent: indent,
                headIndent: indent + hanging,
                tabStop: indent + hanging)

            let itemStart = out.length
            out.append(NSAttributedString(
                string: marker + "\t",
                attributes: builder.attributes(for: style, paragraph: paragraph)))
            let content = builder.build(item.content, base: .listItem, paragraph: paragraph)
            applyColorOverride(options.textColor, to: content)
            out.append(content)
            // An item that has not been revealed yet stays in the text with the
            // same metrics: only the colour goes to zero, so that layout and
            // autoscale do not change from one step to the next.
            if item.isHidden {
                out.addAttribute(.init(kCTForegroundColorAttributeName as String),
                                 value: CGColor(gray: 0, alpha: 0),
                                 range: NSRange(location: itemStart, length: out.length - itemStart))
            }
            if index < list.items.count - 1 {
                out.append(NSAttributedString(
                    string: "\n", attributes: builder.attributes(for: style, paragraph: paragraph)))
            }
        }

        return TextSlideNode(kind: .list,
                             block: TextBlock(attributed: out, width: width),
                             referenceFontSize: style.size * scale)
    }

    // MARK: - Code

    private func codeNode(_ code: CodeBlock, width: CGFloat, scale: CGFloat,
                          builder: AttributedBuilder) -> SlideNode {
        var style = sheet.style(.code)
        let highlighter = CodeHighlighter()
        let palette = sheet.codeColors
        let plainColor = palette.count >= 5 ? palette[4] : style.color

        // `code-background: box(theme)` / `window(theme)` brings in the colours
        // of that highlight.js theme in place of the five `codeColors` of the
        // presentation.
        let frame = options.codeFrame
        let theme = frame?.themeName.flatMap(HighlightTheme.named)
        let isWindow = frame?.isWindow ?? false

        // Line numbers: in a monospaced font a right-aligned column of digits is
        // enough, with no separate column to keep in step.
        let gutterWidth = code.showsLineNumbers ? String(code.lines.count).count : 0
        func gutter(_ number: Int) -> String {
            guard gutterWidth > 0 else { return "" }
            return String(repeating: " ", count: gutterWidth - String(number).count)
                + String(number) + "  "
        }

        var padding = style.size * scale * 0.7
        let titleBar = isWindow ? style.size * scale * 1.9 : 0

        // Width fitting: code must not be wrapped, it shrinks until the longest
        // line fits.
        let probeStyle = style.scaled(by: scale)
        let probeParagraph = builder.paragraphStyle(for: probeStyle)
        var widest: CGFloat = 0
        for (offset, line) in code.lines.enumerated() where !line.isEmpty {
            let probe = NSAttributedString(
                string: gutter(offset + 1) + line,
                attributes: builder.attributes(for: style, paragraph: probeParagraph))
            widest = max(widest, TextBlock(attributed: probe,
                                           width: .greatestFiniteMagnitude).size.width)
        }
        let available = max(width - padding * 2, 1)
        var widthFit: CGFloat = 1
        if widest > available, widest > 0 {
            widthFit = available / widest
            style.size *= widthFit
            padding = style.size * scale * 0.7
        }

        let scaledStyle = style.scaled(by: scale)
        let paragraph = builder.paragraphStyle(for: scaledStyle, lineBreakMode: .byClipping)
        let out = NSMutableAttributedString()
        let dimmed = !code.highlightedLines.isEmpty

        // highlight.js knows 194 languages and looks at the whole block, so it
        // also recognises multi-line strings and comments. When the engine is
        // not there, or does not know the language, the built-in highlighter
        // takes over.
        var engineLines: [[HighlightEngine.Span]]?
        if let language = code.language, HighlightEngine.shared.knows(language) {
            engineLines = HighlightEngine.shared.spans(in: code.lines, language: language)
        }

        func append(_ text: String, color: ColorValue, italic: Bool = false) {
            guard !text.isEmpty else { return }
            var tokenStyle = style
            tokenStyle.color = color
            if italic { tokenStyle.italic = true }
            out.append(NSAttributedString(
                string: text, attributes: builder.attributes(for: tokenStyle, paragraph: paragraph)))
        }

        for (offset, line) in code.lines.enumerated() {
            let isDimmed = dimmed && !code.highlightedLines.contains(offset + 1)
            let alpha: CGFloat = isDimmed ? 0.35 : 1

            if gutterWidth > 0 {
                let base = theme?.foreground ?? plainColor
                append(gutter(offset + 1), color: base.withAlpha(alpha * 0.45))
            }

            func emit(_ text: String, scope: String?, paletteIndex: Int) {
                if let theme {
                    append(text, color: theme.color(for: scope).withAlpha(alpha),
                           italic: theme.isItalic(scope))
                } else {
                    let color = palette.count >= 5 ? palette[paletteIndex] : plainColor
                    append(text, color: color.withAlpha(alpha))
                }
            }

            if let engineLines, offset < engineLines.count {
                for span in engineLines[offset] {
                    emit(span.text, scope: span.scope,
                         paletteIndex: HighlightEngine.paletteIndex(for: span.scope))
                }
            } else {
                var cursor = line.startIndex
                for span in highlighter.spans(in: line, language: code.language) {
                    if cursor < span.range.lowerBound {
                        emit(String(line[cursor..<span.range.lowerBound]), scope: nil,
                             paletteIndex: 4)
                    }
                    emit(String(line[span.range]), scope: nil,
                         paletteIndex: highlighter.colorIndex(for: span.token))
                    cursor = span.range.upperBound
                }
                if cursor < line.endIndex {
                    emit(String(line[cursor...]), scope: nil, paletteIndex: 4)
                }
            }

            if offset < code.lines.count - 1 {
                append("\n", color: theme?.foreground ?? plainColor)
            }
        }

        // The title only shows up together with the window frame.
        var title: NSAttributedString?
        if isWindow, let text = code.title, !text.isEmpty {
            var titleStyle = sheet.style(.code)
            titleStyle.size = style.size * 0.92
            titleStyle.color = (theme?.foreground ?? plainColor).withAlpha(0.75)
            titleStyle.alignment = .center
            let titleParagraph = builder.paragraphStyle(
                for: titleStyle.scaled(by: scale), lineBreakMode: .byTruncatingTail)
            title = NSAttributedString(
                string: text,
                attributes: builder.attributes(for: titleStyle, paragraph: titleParagraph))
        }

        let background: ColorValue?
        if frame == .plain {
            background = nil
        } else {
            background = theme?.background ?? options.codeBackground ?? defaultCodeBackground()
        }

        let block = TextBlock(attributed: out, width: width - padding * 2)
        return CodeSlideNode(block: block, referenceFontSize: scaledStyle.size,
                             padding: padding, background: background,
                             cornerRadius: frame == .plain ? 0 : scaledStyle.size * 0.25,
                             titleBarHeight: titleBar, title: title,
                             controlColors: isWindow ? CodeSlideNode.macOSControls : nil)
    }

    private func defaultCodeBackground() -> ColorValue {
        let background = sheet.backgroundColor
        return background.isLight
            ? ColorValue(red: 0, green: 0, blue: 0, alpha: 0.055)
            : ColorValue(red: 1, green: 1, blue: 1, alpha: 0.075)
    }

    // MARK: - Tables

    private func tableNode(_ table: TableBlock, width: CGFloat, scale: CGFloat,
                           builder: AttributedBuilder) -> SlideNode {
        let headerStyle = sheet.style(.tableHeader)
        let cellStyle = sheet.style(.tableCell)
        let margin = sheet.tableMargin * scale
        let columnCount = max(table.header.count, table.rows.map(\.count).max() ?? 0)
        guard columnCount > 0 else {
            return RuleSlideNode(width: width, thickness: 1, color: sheet.tableSeparatorColor,
                                 referenceFontSize: cellStyle.size * scale)
        }

        func alignment(_ index: Int) -> TextAlign {
            index < table.alignments.count ? table.alignments[index].textAlign : .left
        }

        // The natural width of each column, then normalisation over the
        // available width.
        var naturalWidths = [CGFloat](repeating: 0, count: columnCount)
        func measure(_ content: [Inline], style: ResolvedStyle, role: StyleRole) -> CGFloat {
            let paragraph = builder.paragraphStyle(for: style.scaled(by: scale))
            let string = builder.build(content, base: role, paragraph: paragraph)
            return TextBlock(attributed: string, width: .greatestFiniteMagnitude).size.width
        }
        for (index, cell) in table.header.enumerated() where index < columnCount {
            naturalWidths[index] = max(naturalWidths[index],
                                       measure(cell, style: headerStyle, role: .tableHeader))
        }
        for row in table.rows {
            for (index, cell) in row.enumerated() where index < columnCount {
                naturalWidths[index] = max(naturalWidths[index],
                                           measure(cell, style: cellStyle, role: .tableCell))
            }
        }

        let totalNatural = naturalWidths.reduce(0, +) + margin * CGFloat(columnCount)
        let scaleFactor = totalNatural > width ? width / totalNatural : 1
        let columnWidths = naturalWidths.map { ($0 + margin) * scaleFactor }

        func makeCells(_ row: [[Inline]], style: ResolvedStyle, role: StyleRole) -> [TableSlideNode.Cell] {
            (0..<columnCount).map { index in
                let content = index < row.count ? row[index] : []
                var cellStyle = style
                cellStyle.alignment = alignment(index)
                let paragraph = builder.paragraphStyle(for: cellStyle.scaled(by: scale),
                                                       overrideAlignment: alignment(index))
                let string = builder.build(content, base: role, paragraph: paragraph)
                let available = max(columnWidths[index] - margin, 1)
                return TableSlideNode.Cell(
                    block: TextBlock(attributed: string, width: available),
                    alignment: alignment(index))
            }
        }

        return TableSlideNode(
            headerCells: table.header.isEmpty ? []
                : makeCells(table.header, style: headerStyle, role: .tableHeader),
            bodyRows: table.rows.map { makeCells($0, style: cellStyle, role: .tableCell) },
            columnWidths: columnWidths,
            margin: margin,
            separatorHeight: max(sheet.tableSeparatorHeight * scale, 0.5),
            separatorColor: options.tableSeparatorColor ?? sheet.tableSeparatorColor,
            referenceFontSize: cellStyle.size * scale)
    }

    // MARK: - `[fit]` headers

    /// A block formula. Without the engine it falls back to the TeX source in a
    /// monospaced font: better an unset formula than an empty slide.
    private func mathNodes(_ tex: String, width: CGFloat, scale: CGFloat,
                           builder: AttributedBuilder) -> [SlideNode] {
        var style = sheet.style(.paragraph)
        if let color = options.textColor { style.color = color }
        guard let image = MathEngine.shared.image(for: tex, display: true) else {
            let code = CodeBlock(language: nil, lines: tex.components(separatedBy: "\n"))
            return nodes(for: .code(code), width: width, scale: scale, builder: builder)
        }
        let scaled = style.scaled(by: scale)
        let font = FontResolver.shared.font(for: scaled)
        let em = CTFontGetSize(font)
        let xHeight = CTFontGetXHeight(font)
        var size = CGSize(
            width: image.declaredWidth?.points(fontSize: em, xHeight: xHeight)
                ?? width,
            height: image.declaredHeight?.points(fontSize: em, xHeight: xHeight) ?? em)
        // A formula wider than the margins is scaled down to fit onto the slide
        // instead of spilling over.
        if size.width > width, size.width > 0 {
            let factor = width / size.width
            size = CGSize(width: width, height: size.height * factor)
        }
        return [MathSlideNode(image: image, drawSize: size, color: scaled.color,
                              alignment: layout.forcedAlignment ?? style.alignment,
                              availableWidth: width,
                              referenceFontSize: style.size * scale)]
    }

    /// A drawing handed to an external engine. Without the engine it falls back
    /// to the definition in a monospaced font, which stays readable and says
    /// what is missing.
    private func diagramNodes(_ graph: DiagramBlock, engine: BlockParser.DiagramEngine,
                              width: CGFloat, scale: CGFloat,
                              builder: AttributedBuilder) -> [SlideNode] {
        var style = sheet.style(.paragraph)
        if let color = options.textColor { style.color = color }
        let background = options.backgroundColor ?? sheet.backgroundColor

        let drawing: VectorDrawing?
        switch engine {
        case .mermaid:
            drawing = MermaidEngine.shared.diagram(
                for: graph.definition,
                options: options.graph ?? GraphOptions(),
                background: background,
                textColor: style.color,
                fontFamily: style.fontName)
        case .plot:
            let theme = PlotTheme.make(sheet: sheet,
                                       options: options.plotGraph ?? options.graph ?? GraphOptions(),
                                       textColor: style.color, background: background)
            switch PlotEngine.shared.render(graph.definition, theme: theme, baseURL: images.baseURL) {
            case .chart(let chart):
                drawing = chart
            case .failure(let message):
                // A broken chart shows where it is, on the projector too.
                drawing = PlotDiagnostic.drawing(message: message, textColor: style.color,
                                                 background: background, fontName: style.fontName)
            case .unavailable:
                drawing = nil
            }
        }

        guard let drawing, drawing.size.width > 0, drawing.size.height > 0 else {
            let code = CodeBlock(language: engine == .plot ? "json" : nil,
                                 lines: graph.definition.components(separatedBy: "\n"))
            return nodes(for: .code(code), width: width, scale: scale, builder: builder)
        }

        // The drawing fits the available space, growing if need be: the engines
        // hand it over at their natural size, which on a slide would be a
        // postage stamp. Past the margins the autoscale takes care of it.
        let insets = sheet.contentInsets
        let contentHeight = max(deck.aspectRatio.size.height - insets.top - insets.bottom, 1)
        var size = drawing.size
        let factor = min(width / size.width, contentHeight * 0.78 / size.height)
        size = CGSize(width: size.width * factor, height: size.height * factor)

        guard let node = PDFPageSlideNode(
            pdf: drawing.pdf, drawSize: size,
            alignment: layout.forcedAlignment ?? style.alignment,
            availableWidth: width,
            referenceFontSize: style.size * scale) else { return [] }
        return [node]
    }

    /// A QR code, or the tile that says why there is none.
    ///
    /// The side is the smaller of the column width and half the height of the
    /// content area, times the autoscale factor: half leaves room for a header
    /// and for the visible link the documentation recommends next to the code,
    /// and the factor lets autoscale shrink the code with the text around it.
    /// The colours are the paragraph colour and the slide background, when they
    /// make a scannable pair (`QRColors`).
    private func qrNode(_ block: DiagramBlock, width: CGFloat, scale: CGFloat,
                        builder: AttributedBuilder) -> SlideNode {
        var style = sheet.style(.paragraph)
        if let color = options.textColor { style.color = color }
        let colors = QRColors.resolve(foreground: style.color,
                                      background: options.backgroundColor ?? sheet.backgroundColor)
        let insets = sheet.contentInsets
        let contentHeight = max(deck.aspectRatio.size.height - insets.top - insets.bottom, 1)
        let side = max(min(width, contentHeight * 0.5) * scale, 1)

        let content: QRSlideNode.Content
        var message: TextBlock?
        do {
            content = .code(try QRCode.cachedEncode(block.definition))
        } catch {
            let reason = (error as? QRCodeError)?.description ?? "\(error)"
            content = .failure(reason)
            // The reason, centred in the colour of the modules, at the
            // largest size that fits the tile (but never above the body text).
            var caption = sheet.style(.paragraph)
            caption.color = colors.dark
            caption.alignment = .center
            caption.size = min(caption.size * scale, side / 12)
            caption.lineHeightMultiple = 1
            caption.paragraphSpacing = 0
            caption.paragraphSpacingBefore = 0
            let inner = side * 0.84
            while true {
                let paragraph = builder.paragraphStyle(for: caption)
                let string = NSMutableAttributedString(
                    string: "QR code not generated\n\(reason)",
                    attributes: builder.attributes(for: caption, paragraph: paragraph))
                let block = TextBlock(attributed: string, width: inner)
                message = block
                if block.size.height <= inner || caption.size <= 4 { break }
                caption.size *= 0.9
            }
        }
        return QRSlideNode(content: content, side: side, colors: colors,
                           message: message,
                           alignment: layout.forcedAlignment ?? style.alignment,
                           availableWidth: width,
                           referenceFontSize: style.size * scale)
    }

    /// Grows the header until its longest line touches the margins, and returns
    /// the factor it applied.
    ///
    /// Two passes: the first estimates the factor from the natural width, the
    /// second corrects what is left (kerning does not scale perfectly
    /// proportionally). The limits keep a two-letter header from exploding and a
    /// very long one from vanishing: past those the autoscale takes over.
    static func applyFit(to string: NSMutableAttributedString, width: CGFloat) -> CGFloat {
        guard width > 0, string.length > 0 else { return 1 }
        // A safety margin: a line exactly as wide as the column wraps over a
        // hundredth of a point.
        let target = width * 0.98
        var total: CGFloat = 1

        for pass in 0..<2 {
            let widest = widestLineWidth(in: string)
            guard widest > 1 else { break }
            var factor = target / widest
            if pass == 0 { factor = min(max(factor * total, 0.5), 6) / total }
            guard abs(factor - 1) > 0.005 else { break }
            scaleFonts(in: string, by: factor)
            total *= factor
        }
        return total
    }

    private static func widestLineWidth(in string: NSAttributedString) -> CGFloat {
        let text = string.string as NSString
        let separators = CharacterSet(charactersIn: "\n\u{2028}\u{2029}")
        var widest: CGFloat = 0
        var start = 0
        for index in 0...text.length {
            let atEnd = index == text.length
            let isBreak = !atEnd && separators.contains(
                UnicodeScalar(text.character(at: index)) ?? " ")
            guard atEnd || isBreak else { continue }
            if index > start {
                let line = CTLineCreateWithAttributedString(
                    string.attributedSubstring(from: NSRange(location: start, length: index - start)))
                widest = max(widest, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
            }
            start = index + 1
        }
        return widest
    }

    /// Scales size and kerning together: kerning is an absolute value, so
    /// leaving it alone makes the enlarged header wider than expected.
    static func scaleFonts(in string: NSMutableAttributedString, by factor: CGFloat) {
        guard factor != 1 else { return }
        let whole = NSRange(location: 0, length: string.length)
        let fontKey = NSAttributedString.Key(kCTFontAttributeName as String)
        string.enumerateAttribute(fontKey, in: whole) { value, range, _ in
            guard let font = value as! CTFont? else { return }
            string.addAttribute(fontKey,
                                value: CTFontCreateCopyWithAttributes(
                                    font, CTFontGetSize(font) * factor, nil, nil),
                                range: range)
        }
        let kernKey = NSAttributedString.Key(kCTKernAttributeName as String)
        string.enumerateAttribute(kernKey, in: whole) { value, range, _ in
            guard let kern = value as? CGFloat else { return }
            string.addAttribute(kernKey, value: kern * factor, range: range)
        }
    }

    // MARK: - Foreground images and notes

    private func imageNode(_ ref: ImageRef, width: CGFloat, scale: CGFloat) -> SlideNode {
        let image = images.image(for: ref)
        let aspect: CGFloat
        if let image, image.height > 0 {
            aspect = CGFloat(image.width) / CGFloat(image.height)
        } else {
            aspect = 16.0 / 9.0
        }
        var drawWidth = width
        if let percent = ref.scalePercent { drawWidth = width * CGFloat(percent) / 100 }
        let drawSize = CGSize(width: drawWidth, height: drawWidth / max(aspect, 0.01))
        let radius = CGFloat(ref.cornerRadius ?? deck.imageCornerRadius ?? 0) * scale
        return ImageSlideNode(image: image, drawSize: drawSize, cornerRadius: radius,
                              placeholderColor: sheet.tableSeparatorColor,
                              referenceFontSize: sheet.style(.paragraph).size * scale)
    }

    private func footnoteNode(_ note: FootnoteBlock, width: CGFloat, scale: CGFloat,
                              builder: AttributedBuilder) -> SlideNode {
        var style = sheet.style(.footnote)
        if let color = options.footnoteColor { style.color = color }
        let paragraph = builder.paragraphStyle(for: style.scaled(by: scale))
        let string = NSMutableAttributedString(
            string: "\(note.name) ",
            attributes: builder.attributes(for: style, paragraph: paragraph))
        string.append(builder.build(note.content, base: .footnote, paragraph: paragraph))
        applyColorOverride(options.footnoteColor, to: string)
        return TextSlideNode(kind: .footnote,
                             block: TextBlock(attributed: string, width: width),
                             referenceFontSize: style.size * scale)
    }

    /// The `[.text:]` / `[.header:]` directives repaint the whole block.
    private func applyColorOverride(_ color: ColorValue?, to string: NSMutableAttributedString) {
        guard let color, string.length > 0 else { return }
        string.addAttribute(.init(kCTForegroundColorAttributeName as String),
                            value: color.cgColor,
                            range: NSRange(location: 0, length: string.length))
    }
}

extension TableAlignment {
    var textAlign: TextAlign {
        switch self {
        case .left: return .left
        case .center: return .center
        case .right: return .right
        }
    }
}
