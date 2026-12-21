import Foundation

/// Where every slide of a deck sits in its Markdown: the text and the
/// one-based inclusive line range, for `read_slide_source`.
///
/// The parser does not keep positions, so the split is redone here with the
/// same rules as `DeckParser`: leading metadata, `---` separators outside
/// fences, `slide-dividers` headings, and chunks holding only directives (or
/// nothing) that make no slide. It runs on the comment-stripped text, which
/// keeps one line for every line, so line numbers are those of the file. The
/// text returned is the original, comments included. When the count does not
/// agree with the parser's the map says so rather than misattributing lines.
struct SlideSourceMap {
    struct Entry {
        var markdown: String
        var startLine: Int
        var endLine: Int
    }

    let entries: [Entry]
    /// The leading `key: value` lines, if any.
    let metadata: Entry?

    init?(source raw: String, deck: SlideDeck) {
        // The parser splits CRLF into two lines (`.newlines` matches each
        // character): blank lines change nothing in the split, so it is safe
        // to count lines as an editor does.
        let source = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let original = source.components(separatedBy: .newlines)
        let lines = DeckParser.strippingComments(source).components(separatedBy: .newlines)
        guard lines.count == original.count else { return nil }
        let commands = CommandParser()

        // 1. Leading metadata, as `DeckParser.parse` reads it.
        var cursor = 0
        var sawMetadata = false
        while cursor < lines.count {
            let trimmed = lines[cursor].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if sawMetadata { cursor += 1; continue }
                break
            }
            guard commands.documentCommand(in: trimmed) != nil
                    || commands.unknownDocumentCommandKey(in: trimmed) != nil else { break }
            sawMetadata = true
            cursor += 1
        }
        metadata = sawMetadata
            ? Entry(markdown: original[0..<cursor].joined(separator: "\n")
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                    startLine: 1, endLine: cursor)
            : nil

        // 2. The chunks between separators, with their line ranges.
        var chunks: [Range<Int>] = []
        var start = cursor
        var insideFence = false
        let dividers = deck.options.headersAsSlideDividers
        for index in cursor..<lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { insideFence.toggle() }
            if !insideFence, SlideSourceMap.isSeparator(trimmed) {
                chunks.append(start..<index)
                start = index + 1
                continue
            }
            if !insideFence, !dividers.isEmpty, let level = SlideSourceMap.headerLevel(trimmed),
               dividers.contains(level),
               lines[start..<index].contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                chunks.append(start..<index)
                start = index
            }
        }
        chunks.append(start..<lines.count)

        // 3. Only the chunks that become slides.
        var entries: [Entry] = []
        for chunk in chunks {
            let hasContent = lines[chunk].contains { line in
                if let command = commands.slideCommand(in: line) {
                    // The parser keeps the column markers in the flow as text,
                    // so they count; every other directive does not.
                    return ["column", "end-columns", "endcolumns"].contains(command.key)
                }
                return !line.trimmingCharacters(in: .whitespaces).isEmpty
            }
            guard hasContent else { continue }
            // Blank lines at the edges belong to the separator, not to the slide.
            var first = chunk.lowerBound
            var last = chunk.upperBound - 1
            while first < last, original[first].trimmingCharacters(in: .whitespaces).isEmpty { first += 1 }
            while last > first, original[last].trimmingCharacters(in: .whitespaces).isEmpty { last -= 1 }
            entries.append(Entry(markdown: original[first...last].joined(separator: "\n"),
                                 startLine: first + 1, endLine: last + 1))
        }
        guard entries.count == deck.slides.count else { return nil }
        self.entries = entries
    }

    private static func isSeparator(_ line: String) -> Bool {
        let stripped = line.replacingOccurrences(of: " ", with: "")
        return stripped.count >= 3 && stripped.allSatisfy { $0 == "-" }
    }

    private static func headerLevel(_ line: String) -> Int? {
        guard line.hasPrefix("#") else { return nil }
        let level = line.prefix { $0 == "#" }.count
        return level <= 6 ? level : nil
    }
}
