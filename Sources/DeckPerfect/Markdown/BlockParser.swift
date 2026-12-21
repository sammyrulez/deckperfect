import Foundation

/// Turns the text of a single slide into blocks.
/// The `[.key: value]` directives and the leading metadata have already been
/// taken out by `DeckParser`, which passes them separately.
public struct BlockParser {
    private let inline = InlineParser()
    private let treatParagraphsAsPresenterNotes: Bool
    private let defaultCodeLanguage: String?
    /// The fences that are drawings rather than code.
    ///
    /// `mermaid` is the documented name. Observable Plot has no published
    /// syntax: `plot` follows the same rule as the others — the fence carries
    /// the name of the engine — and `chart` is an alias.
    public enum DiagramEngine { case mermaid, plot }

    public static func diagramEngine(_ language: String?) -> DiagramEngine? {
        switch language?.lowercased() {
        case "mermaid": return .mermaid
        case "plot", "chart", "observable-plot", "observableplot": return .plot
        default: return nil
        }
    }

    /// Reads the metadata line of a code fence.
    ///
    /// The language may be followed by comma-separated commands in square
    /// brackets: `objectivec, [.line-numbers: true]`.
    public static func fenceMetadata(_ info: String)
        -> (language: String?, lineNumbers: Bool, title: String?, description: String?) {
        var language: String?
        var lineNumbers = false
        var title: String?
        var description: String?

        var rest = Substring(info)
        while !rest.isEmpty {
            rest = Substring(rest.drop { $0 == "," || $0.isWhitespace })
            guard !rest.isEmpty else { break }
            if rest.first == "[" {
                guard let close = rest.firstIndex(of: "]") else { break }
                let command = rest[rest.index(after: rest.startIndex)..<close]
                rest = rest[rest.index(after: close)...]
                let parts = command.split(separator: ":", maxSplits: 1)
                let key = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                    .lowercased()
                let value = parts.count > 1
                    ? parts[1].trimmingCharacters(in: .whitespaces) : ""
                switch key {
                case "line-numbers": lineNumbers = value.isEmpty || value.lowercased() != "false"
                case "title": title = value.isEmpty ? nil : value
                case "description", "desc":
                    // Descriptions containing punctuation are written in quotes.
                    description = value.isEmpty
                        ? nil
                        : value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                default: break
                }
                continue
            }
            let token = rest.prefix { $0 != "," && $0 != "[" }
            rest = rest[token.endIndex...]
            let name = token.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty, language == nil { language = name }
        }
        return (language, lineNumbers, title, description)
    }

    /// The header levels on which `fit-header:` applies `[fit]` automatically.
    private let fitHeaderLevels: Set<Int>

    public init(treatParagraphsAsPresenterNotes: Bool = false,
                defaultCodeLanguage: String? = nil,
                fitHeaderLevels: Set<Int> = []) {
        self.treatParagraphsAsPresenterNotes = treatParagraphsAsPresenterNotes
        self.defaultCodeLanguage = defaultCodeLanguage
        self.fitHeaderLevels = fitHeaderLevels
    }

    public func parse(_ source: String) -> [Block] {
        parseSlide(source).blocks
    }

    /// Like `parse`, and in addition returns the values of every
    /// `code-highlight` directive it met, in the order they appear — including
    /// the ones bound to a code block. `DeckParser` uses them as the slide
    /// fallback: the last one applies to the blocks that have no sequence of
    /// their own, as it has always done.
    public func parseSlide(_ source: String)
        -> (blocks: [Block], highlightDirectives: [String]) {
        var blocks: [Block] = []
        // Directives waiting for the next code block.
        var pendingHighlights: [String] = []
        var all: [String] = []
        let lines = source.components(separatedBy: .newlines)
        var i = 0

        while i < lines.count {
            let raw = lines[i]
            let line = raw.trimmingCharacters(in: .whitespaces)

            if line.isEmpty { i += 1; continue }

            if line == DeckParser.columnMarker { blocks.append(.columnBreak); i += 1; continue }
            if line == DeckParser.endColumnsMarker { blocks.append(.endColumns); i += 1; continue }

            if line.hasPrefix(DeckParser.codeHighlightMarker) {
                let value = String(line.dropFirst(DeckParser.codeHighlightMarker.count))
                pendingHighlights.append(value)
                all.append(value)
                i += 1
                continue
            }

            // --- presenter note: ^ text
            if line.hasPrefix("^") {
                var noteLines: [String] = []
                while i < lines.count {
                    let l = lines[i].trimmingCharacters(in: .whitespaces)
                    guard l.hasPrefix("^") else { break }
                    noteLines.append(String(l.dropFirst()).trimmingCharacters(in: .whitespaces))
                    i += 1
                }
                blocks.append(.presenterNote(inline.parse(noteLines.joined(separator: " "))))
                continue
            }

            // --- footnote definition: [^name]: text
            if line.hasPrefix("[^"), let colon = line.range(of: "]:") {
                let name = String(line[line.index(line.startIndex, offsetBy: 2)..<colon.lowerBound])
                let body = String(line[colon.upperBound...]).trimmingCharacters(in: .whitespaces)
                blocks.append(.footnote(FootnoteBlock(name: name, content: inline.parse(body))))
                i += 1
                continue
            }

            // --- block formula: `$$` alone opens and closes
            if line.trimmingCharacters(in: .whitespaces) == "$$" {
                var formulaLines: [String] = []
                i += 1
                while i < lines.count,
                      lines[i].trimmingCharacters(in: .whitespaces) != "$$" {
                    formulaLines.append(lines[i])
                    i += 1
                }
                if i < lines.count { i += 1 }
                let tex = formulaLines.joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !tex.isEmpty { blocks.append(.math(tex)) }
                continue
            }

            // --- fenced code block
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                let fence = String(line.prefix(3))
                let info = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < lines.count {
                    let l = lines[i]
                    if l.trimmingCharacters(in: .whitespaces).hasPrefix(fence) { i += 1; break }
                    // A directive inside the fence is not code: as always, it applies to the slide.
                    if l.hasPrefix(DeckParser.codeHighlightMarker) {
                        all.append(String(l.dropFirst(DeckParser.codeHighlightMarker.count)))
                        i += 1
                        continue
                    }
                    codeLines.append(l)
                    i += 1
                }
                // `swift, [.line-numbers: true], [.title: Location.swift]`
                let meta = BlockParser.fenceMetadata(info)
                // `qr, [.description: Open the project website]`. Unlike a
                // drawing, an empty fence is kept: Deckset shows an error image
                // for it, and the author must see why nothing was encoded.
                if meta.language?.lowercased() == "qr" {
                    let text = codeLines.joined(separator: "\n")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    blocks.append(.qr(DiagramBlock(definition: text,
                                                   description: meta.description)))
                    pendingHighlights = []
                    continue
                }
                if let engine = BlockParser.diagramEngine(meta.language) {
                    let definition = codeLines.joined(separator: "\n")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !definition.isEmpty {
                        let diagram = DiagramBlock(definition: definition,
                                                   description: meta.description)
                        blocks.append(engine == .mermaid ? .mermaid(diagram) : .plot(diagram))
                    }
                    // A drawing is not a code block: the pending directives do
                    // not bind to it, and must not step over it to bind to the
                    // code block that comes next either. They stay among the
                    // slide ones, like every directive without a block.
                    pendingHighlights = []
                    continue
                }
                // The first step already applies the first directive; `all` and
                // `none` are real steps, with no dimmed lines.
                let steps = pendingHighlights.map { CommandParser().lineRanges($0) }
                pendingHighlights = []
                blocks.append(.code(CodeBlock(
                    language: meta.language ?? defaultCodeLanguage,
                    lines: codeLines,
                    showsLineNumbers: meta.lineNumbers,
                    highlightedLines: steps.last ?? [],
                    highlightSteps: steps,
                    title: meta.title)))
                continue
            }

            // --- horizontal rule (the slide separator has already been consumed)
            if isRule(line) { blocks.append(.rule); i += 1; continue }

            // --- ATX header
            if line.hasPrefix("#") {
                var level = 0
                var idx = line.startIndex
                while idx < line.endIndex, line[idx] == "#", level < 6 {
                    level += 1
                    idx = line.index(after: idx)
                }
                var rest = String(line[idx...]).trimmingCharacters(in: .whitespaces)
                var fit = fitHeaderLevels.contains(level)
                if rest.lowercased().hasPrefix("[fit]") {
                    fit = true
                    rest = String(rest.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                }
                blocks.append(.header(level: level, fit: fit, content: inline.parse(rest)))
                i += 1
                continue
            }

            // --- block quote
            if line.hasPrefix(">") {
                var quoteLines: [String] = []
                while i < lines.count {
                    let l = lines[i].trimmingCharacters(in: .whitespaces)
                    guard l.hasPrefix(">") else { break }
                    quoteLines.append(String(l.dropFirst()).trimmingCharacters(in: .whitespaces))
                    i += 1
                }
                // The author is written outside the quote, on a line that
                // starts with `--`.
                var lookahead = i
                while lookahead < lines.count,
                      lines[lookahead].trimmingCharacters(in: .whitespaces).isEmpty {
                    lookahead += 1
                }
                if lookahead < lines.count {
                    let candidate = lines[lookahead].trimmingCharacters(in: .whitespaces)
                    if candidate.hasPrefix("--"), !isRule(candidate) {
                        quoteLines.append(candidate)
                        i = lookahead + 1
                    }
                }
                blocks.append(.quote(makeQuote(from: quoteLines)))
                continue
            }

            // --- table
            if raw.contains("|"), i + 1 < lines.count, isTableDelimiter(lines[i + 1]) {
                var tableLines: [String] = []
                while i < lines.count, lines[i].contains("|") {
                    tableLines.append(lines[i])
                    i += 1
                }
                if let table = makeTable(from: tableLines) {
                    blocks.append(.table(table))
                    continue
                }
            }

            // --- list
            if listMarker(raw) != nil {
                var itemLines: [String] = []
                while i < lines.count {
                    let l = lines[i]
                    if l.trimmingCharacters(in: .whitespaces).isEmpty { break }
                    // A directive among the items is not text: it closes the list.
                    if l.hasPrefix(DeckParser.codeHighlightMarker) { break }
                    if listMarker(l) == nil && itemLines.isEmpty { break }
                    if listMarker(l) == nil {
                        // continuation of the previous item
                        itemLines[itemLines.count - 1] += " " + l.trimmingCharacters(in: .whitespaces)
                    } else {
                        itemLines.append(l)
                    }
                    i += 1
                }
                blocks.append(.list(makeList(from: itemLines)))
                continue
            }

            // --- paragraph (adjacent lines are joined)
            var paragraphLines: [String] = []
            while i < lines.count {
                let l = lines[i]
                let t = l.trimmingCharacters(in: .whitespaces)
                if t.isEmpty || t.hasPrefix("#") || t.hasPrefix(">") || t.hasPrefix("^")
                    || t.hasPrefix("```") || t.hasPrefix("~~~") || t == "$$"
                    || isRule(t) || listMarker(l) != nil
                    || t.hasPrefix(DeckParser.codeHighlightMarker) {
                    break
                }
                paragraphLines.append(t)
                i += 1
            }
            guard !paragraphLines.isEmpty else { i += 1; continue }
            // Joined with a line break, not with a space: a hand-written break
            // is honoured, and `InlineParser` turns it into a `.lineBreak`.
            let text = paragraphLines.joined(separator: "\n")
            let nodes = inline.parse(text)

            // A paragraph made only of images becomes a sequence of image
            // blocks: consecutive lines such as `![left](a)` and `![right](b)`
            // end up in a single paragraph, but they are two distinct backgrounds.
            if let onlyImages = imageBlocks(in: nodes) {
                blocks.append(contentsOf: onlyImages.map { Block.image($0) })
                continue
            }
            if treatParagraphsAsPresenterNotes {
                blocks.append(.presenterNote(nodes))
            } else {
                blocks.append(.paragraph(nodes))
            }
        }

        return (blocks, all)
    }

    // MARK: - Helper

    private func isRule(_ line: String) -> Bool {
        let stripped = line.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3 else { return false }
        return stripped.allSatisfy { $0 == "-" } || stripped.allSatisfy { $0 == "*" }
            || stripped.allSatisfy { $0 == "_" }
    }

    /// The images of a paragraph that contains nothing else, or `nil`.
    private func imageBlocks(in nodes: [Inline]) -> [ImageRef]? {
        let significant = nodes.filter {
            if case .text(let t) = $0 { return !t.trimmingCharacters(in: .whitespaces).isEmpty }
            if case .lineBreak = $0 { return false }
            return true
        }
        guard !significant.isEmpty else { return nil }
        var refs: [ImageRef] = []
        for node in significant {
            guard case .image(let ref) = node, ref.placement != .inline else { return nil }
            refs.append(ref)
        }
        return refs
    }

    private func makeQuote(from lines: [String]) -> QuoteBlock {
        var body = lines
        var author: [Inline]?
        // The last line starting with `--` is the author.
        if let last = body.last, last.hasPrefix("--") {
            let text = String(last.drop(while: { $0 == "-" })).trimmingCharacters(in: .whitespaces)
            author = inline.parse(text)
            body.removeLast()
        }
        let text = body.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return QuoteBlock(content: inline.parse(text), author: author)
    }

    private struct Marker {
        var level: Int
        var ordered: Bool
        var number: Int
        var contentStart: String.Index
    }

    private func listMarker(_ line: String) -> Marker? {
        var indent = 0
        var idx = line.startIndex
        while idx < line.endIndex, line[idx] == " " || line[idx] == "\t" {
            indent += line[idx] == "\t" ? 4 : 1
            idx = line.index(after: idx)
        }
        guard idx < line.endIndex else { return nil }
        let level = indent / 2   // two spaces of indent per level

        // unordered
        if line[idx] == "-" || line[idx] == "*" || line[idx] == "+" {
            let next = line.index(after: idx)
            guard next < line.endIndex, line[next] == " " else { return nil }
            return Marker(level: level, ordered: false, number: 0,
                          contentStart: line.index(after: next))
        }
        // ordered
        var digits = ""
        var cursor = idx
        while cursor < line.endIndex, line[cursor].isNumber {
            digits.append(line[cursor])
            cursor = line.index(after: cursor)
        }
        if !digits.isEmpty, cursor < line.endIndex, line[cursor] == "." || line[cursor] == ")" {
            let next = line.index(after: cursor)
            guard next < line.endIndex, line[next] == " " else { return nil }
            return Marker(level: level, ordered: true, number: Int(digits) ?? 1,
                          contentStart: line.index(after: next))
        }
        return nil
    }

    private func makeList(from lines: [String]) -> ListBlock {
        var items: [ListItem] = []
        var ordered = false
        for line in lines {
            guard let marker = listMarker(line) else { continue }
            if marker.ordered { ordered = true }
            let text = String(line[marker.contentStart...]).trimmingCharacters(in: .whitespaces)
            items.append(ListItem(content: inline.parse(text), level: marker.level,
                                  ordered: marker.ordered, number: marker.number))
        }
        return ListBlock(items: items, ordered: ordered)
    }

    private func isTableDelimiter(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.contains("-"), t.contains("|") || t.contains("-") else { return false }
        return t.allSatisfy { $0 == "-" || $0 == ":" || $0 == "|" || $0 == " " }
    }

    private func splitRow(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private func makeTable(from lines: [String]) -> TableBlock? {
        guard lines.count >= 2 else { return nil }
        let header = splitRow(lines[0]).map { inline.parse($0) }
        let alignments = splitRow(lines[1]).map { spec -> TableAlignment in
            let left = spec.hasPrefix(":")
            let right = spec.hasSuffix(":")
            if left && right { return .center }
            if right { return .right }
            return .left
        }
        var rows: [[[Inline]]] = []
        for line in lines.dropFirst(2) {
            let cells = splitRow(line).map { inline.parse($0) }
            guard !cells.isEmpty else { continue }
            rows.append(cells)
        }
        return TableBlock(header: header, rows: rows, alignments: alignments)
    }
}
