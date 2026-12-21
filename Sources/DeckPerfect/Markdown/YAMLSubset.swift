import Foundation

/// A YAML value, as far as the frontmatter needs one.
///
/// Scalars are kept as the text the author wrote — `true`, `20` and `2026-12-01`
/// stay strings — because the settings they feed are read by the same code that
/// reads the plain `key: value` commands, and that code already knows what a
/// boolean or a number looks like. Only null is told apart: an empty value, `~` or
/// `null` written without quotes.
public indirect enum YAMLNode: Equatable {
    case null
    case scalar(String)
    case sequence([YAMLNode])
    /// The entries in source order; a repeated key appears twice.
    case mapping([YAMLEntry])
}

public struct YAMLEntry: Equatable {
    public var key: String
    public var value: YAMLNode

    public init(key: String, value: YAMLNode) {
        self.key = key
        self.value = value
    }
}

/// Why a block is not YAML. `line` is 1-based, counted from the first line of the
/// text handed to `YAMLSubset.parse`.
public struct YAMLError: Error, Equatable, CustomStringConvertible {
    public var line: Int
    public var message: String

    public init(line: Int, message: String) {
        self.line = line
        self.message = message
    }

    public var description: String { "line \(line): \(message)" }
}

/// The subset of YAML that note properties are written in — what Obsidian and the
/// other Markdown editors put in a leading `---` block — read without any
/// dependency.
///
/// Supported: block mappings and block sequences (also with the `- ` at the level
/// of the parent key, and with compact `- key: value` items), nested to any depth;
/// flow sequences and mappings (`[a, b]`, `{a: 1}`), also across lines; plain,
/// single-quoted (`''` is a quote) and double-quoted (backslash escapes) scalars,
/// quoted ones also across lines; comments, which start at a `#` at the start of
/// a line or after a space; literal (`|`) and folded (`>`) block scalars with the
/// chomping (`-`, `+`) and indentation indicators. Tags (`!!str`) and anchors
/// (`&a`) are skipped.
///
/// Not supported, and reported as errors: aliases (`*a`), complex keys (`? `),
/// tabs in indentation, directives and multiple documents. The point is never to
/// guess: a block that is not clearly YAML must fail, so that the caller can
/// leave it on the slide where the author sees it.
public enum YAMLSubset {
    public static func parse(_ text: String) throws -> YAMLNode {
        var rows = text.components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
        // The newline that ends the last line does not open another one.
        if rows.count > 1, rows.last == "" { rows.removeLast() }
        var reader = Reader(lines: rows.enumerated().map { Line(number: $0.offset + 1, raw: $0.element) })
        return try reader.document()
    }
}

// MARK: - Lines

private struct Line {
    let number: Int
    /// Leading spaces. A tab is not indentation in YAML: it stays in `text`.
    var indent: Int
    /// What follows the indentation.
    var text: String

    init(number: Int, raw: String) {
        self.number = number
        let spaces = raw.prefix { $0 == " " }.count
        indent = spaces
        text = String(raw.dropFirst(spaces))
    }

    init(number: Int, indent: Int, text: String) {
        self.number = number
        self.indent = indent
        self.text = text
    }

    var isBlank: Bool { text.allSatisfy { $0 == " " || $0 == "\t" } }
    var isComment: Bool { text.drop { $0 == " " || $0 == "\t" }.hasPrefix("#") }
    /// Neither blank nor a comment: a line that carries structure.
    var isSignificant: Bool { !isBlank && !isComment }
    var isSequenceItem: Bool { text == "-" || text.hasPrefix("- ") || text.hasPrefix("-\t") }
}

// MARK: - Block structure

private struct Reader {
    var lines: [Line]
    var index = 0

    init(lines: [Line]) { self.lines = lines }

    func error(_ line: Int, _ message: String) -> YAMLError { YAMLError(line: line, message: message) }

    /// Moves past blank and comment lines and returns the next line that carries
    /// structure, without consuming it.
    mutating func peek() throws -> Line? {
        while index < lines.count, !lines[index].isSignificant { index += 1 }
        guard index < lines.count else { return nil }
        let line = lines[index]
        if line.text.first == "\t" { throw error(line.number, "tabs are not allowed in indentation") }
        return line
    }

    mutating func document() throws -> YAMLNode {
        guard let first = try peek() else { return .null }
        let node = try block(indent: first.indent, parentIndent: -1)
        if let extra = try peek() { throw error(extra.number, "unexpected content") }
        return node
    }

    /// The node that starts on the current line, which is significant and sits at
    /// `indent`.
    mutating func block(indent: Int, parentIndent: Int) throws -> YAMLNode {
        let line = lines[index]
        if line.isSequenceItem { return try sequence(indent: indent) }
        if try Reader.mappingKey(line.text, line: line.number) != nil { return try mapping(indent: indent) }
        return try value(line.text, parentIndent: parentIndent)
    }

    mutating func mapping(indent: Int) throws -> YAMLNode {
        var entries: [YAMLEntry] = []
        while let line = try peek(), line.indent == indent {
            guard let (key, rest) = try Reader.mappingKey(line.text, line: line.number) else {
                throw error(line.number, "expected `key: value`")
            }
            let node = try value(rest, parentIndent: indent, sequenceAtSameIndent: true)
            entries.append(YAMLEntry(key: key, value: node))
        }
        if let line = try peek(), line.indent > indent { throw error(line.number, "unexpected indentation") }
        return .mapping(entries)
    }

    mutating func sequence(indent: Int) throws -> YAMLNode {
        var items: [YAMLNode] = []
        while let line = try peek(), line.indent == indent, line.isSequenceItem {
            let afterDash = line.text.dropFirst()
            let gap = afterDash.prefix { $0 == " " }.count
            let rest = String(afterDash.dropFirst(gap))
            let probe = Line(number: line.number, indent: indent + 1 + gap, text: rest)
            let startsBlock = try probe.isSequenceItem || Reader.mappingKey(rest, line: line.number) != nil
            if probe.isSignificant, startsBlock {
                // `- key: value` and `- - a`: the item is a block that starts at the
                // column after the dash, as if it were on a line of its own.
                lines[index] = probe
                items.append(try block(indent: probe.indent, parentIndent: indent))
            } else {
                items.append(try value(rest, parentIndent: indent))
            }
        }
        if let line = try peek(), line.indent > indent { throw error(line.number, "unexpected indentation") }
        return .sequence(items)
    }

    // MARK: Values

    /// The value that starts with `text` on the current line (after a key's colon,
    /// a dash, or alone): consumes that line and whatever lines belong to the value.
    mutating func value(_ text: String, parentIndent: Int, sequenceAtSameIndent: Bool = false) throws -> YAMLNode {
        let line = lines[index]
        var t = Substring(text).drop { $0 == " " || $0 == "\t" }

        // Tags and anchors are properties of the node, not part of it.
        while let first = t.first, first == "!" || first == "&" {
            t = t.drop { $0 != " " && $0 != "\t" }.drop { $0 == " " || $0 == "\t" }
        }

        guard let first = t.first, first != "#" else {
            // Nothing on this line: the value is the block below, or null.
            index += 1
            guard let next = try peek() else { return .null }
            if next.indent > parentIndent { return try block(indent: next.indent, parentIndent: parentIndent) }
            if sequenceAtSameIndent, next.indent == parentIndent, next.isSequenceItem {
                return try sequence(indent: next.indent)
            }
            return .null
        }

        switch first {
        case "*": throw error(line.number, "aliases are not supported")
        case "@", "`", "%": throw error(line.number, "«\(first)» cannot start a plain value")
        case "?": throw error(line.number, "complex keys are not supported")
        case "|", ">": return try blockScalar(header: t, parentIndent: parentIndent)
        case "'", "\"": return try quoted(String(t))
        case "[", "{": return try flow(String(t))
        default: return try plain(String(t), parentIndent: parentIndent)
        }
    }

    mutating func plain(_ text: String, parentIndent: Int) throws -> YAMLNode {
        let first = lines[index]
        let head = Reader.strippingComment(text)
        try Reader.checkPlain(head, line: first.number)
        index += 1

        var result = head
        var blanks = 0
        // A plain scalar goes on over the lines more indented than its parent,
        // folded: a line break is a space, an empty line a newline.
        while index < lines.count {
            let line = lines[index]
            if line.isBlank { blanks += 1; index += 1; continue }
            if line.indent <= parentIndent || line.isComment { break }
            if line.text.first == "\t" { throw error(line.number, "tabs are not allowed in indentation") }
            let part = Reader.strippingComment(line.text)
            try Reader.checkPlain(part, line: line.number)
            result += blanks == 0 ? " " : String(repeating: "\n", count: blanks)
            result += part
            blanks = 0
            index += 1
        }
        if result == head, ["", "~", "null", "Null", "NULL"].contains(head) { return .null }
        return .scalar(result)
    }

    mutating func quoted(_ text: String) throws -> YAMLNode {
        let first = lines[index]
        var accumulated = text
        var next = index + 1
        var blanks = 0
        while true {
            if let (value, end) = try Reader.scanQuoted(Array(accumulated), from: 0, line: first.number) {
                let after = Array(accumulated)[end...]
                if !Reader.isBlankOrComment(String(after)) {
                    throw error(first.number, "unexpected text after the quoted value")
                }
                index = next
                return .scalar(value)
            }
            guard next < lines.count else { throw error(first.number, "unterminated quoted value") }
            let line = lines[next]
            next += 1
            if line.isBlank { blanks += 1; continue }
            accumulated += blanks == 0 ? " " : String(repeating: "\n", count: blanks)
            accumulated += line.text.trimmingCharacters(in: .whitespaces)
            blanks = 0
        }
    }

    mutating func flow(_ text: String) throws -> YAMLNode {
        let first = lines[index]
        var accumulated = text
        var next = index + 1
        while true {
            var scanner = FlowScanner(chars: Array(accumulated), line: first.number)
            do {
                let node = try scanner.document()
                index = next
                return node
            } catch FlowScanner.Incomplete.reachedEnd {
                guard next < lines.count else { throw error(first.number, "unterminated flow collection") }
                accumulated += "\n" + lines[next].text
                next += 1
            }
        }
    }

    mutating func blockScalar(header: Substring, parentIndent: Int) throws -> YAMLNode {
        let line = lines[index]
        let literal = header.first == "|"
        var chomping: Character = "="  // clip
        var indicator: Int?
        var rest = header.dropFirst()
        while let c = rest.first, c == "-" || c == "+" || c.isNumber {
            if c.isNumber {
                guard indicator == nil, let n = c.wholeNumberValue, n > 0 else {
                    throw error(line.number, "invalid indentation indicator")
                }
                indicator = n
            } else {
                guard chomping == "=" else { throw error(line.number, "repeated chomping indicator") }
                chomping = c
            }
            rest = rest.dropFirst()
        }
        guard Reader.isBlankOrComment(String(rest)) else {
            throw error(line.number, "unexpected text after the block scalar header")
        }
        index += 1

        // The content: every following line that is blank or indented deeper than
        // the parent. Comment-looking lines are content here.
        var content: [Line] = []
        while index < lines.count, lines[index].isBlank || lines[index].indent > parentIndent {
            content.append(lines[index])
            index += 1
        }
        let contentIndent = indicator.map { max(parentIndent, 0) + $0 }
            ?? content.first(where: { !$0.isBlank })?.indent ?? 0

        var texts: [String] = []
        for row in content {
            if row.isBlank { texts.append(""); continue }
            guard row.indent >= contentIndent else { throw error(row.number, "bad indentation in a block scalar") }
            texts.append(String(repeating: " ", count: row.indent - contentIndent) + row.text)
        }
        var trailing = 0
        while let last = texts.last, last.isEmpty { texts.removeLast(); trailing += 1 }

        let body = literal ? texts.joined(separator: "\n") : Reader.folded(texts)
        if texts.isEmpty { return .scalar(chomping == "+" ? String(repeating: "\n", count: trailing) : "") }
        switch chomping {
        case "-": return .scalar(body)
        case "+": return .scalar(body + "\n" + String(repeating: "\n", count: trailing))
        default: return .scalar(body + "\n")
        }
    }

    /// The `>` folding: consecutive ordinary lines are joined with a space, an empty
    /// line becomes a newline, and lines indented more than the block (which start
    /// with a space) keep their line breaks.
    static func folded(_ texts: [String]) -> String {
        var out = ""
        var previousIsMoreIndented: Bool?
        var blanks = 0
        for text in texts {
            if text.isEmpty { blanks += 1; continue }
            let moreIndented = text.first == " " || text.first == "\t"
            switch previousIsMoreIndented {
            case nil: out += String(repeating: "\n", count: blanks)
            case false? where !moreIndented: out += blanks == 0 ? " " : String(repeating: "\n", count: blanks)
            default: out += "\n" + String(repeating: "\n", count: blanks)
            }
            out += text
            previousIsMoreIndented = moreIndented
            blanks = 0
        }
        return out
    }

    // MARK: Lexical helpers

    /// `key: rest` when the line is a mapping entry, else nil. The key may be
    /// quoted; a plain key ends at the first colon followed by a space or by the
    /// end of the line.
    static func mappingKey(_ text: String, line: Int) throws -> (String, String)? {
        let chars = Array(text)
        guard let first = chars.first else { return nil }
        if first == "'" || first == "\"" {
            guard let (key, end) = try? scanQuoted(chars, from: 0, line: line) else { return nil }
            var i = end
            while i < chars.count, chars[i] == " " { i += 1 }
            guard i < chars.count, chars[i] == ":",
                  i + 1 == chars.count || chars[i + 1] == " " || chars[i + 1] == "\t" else { return nil }
            return (key, String(chars[(i + 1)...]))
        }
        if "[{#|>*&!%@`?".contains(first) { return nil }
        if first == "-", chars.count == 1 || chars[1] == " " || chars[1] == "\t" { return nil }
        for i in chars.indices {
            if chars[i] == "#", i > 0, chars[i - 1] == " " || chars[i - 1] == "\t" { return nil }
            if chars[i] == ":", i + 1 == chars.count || chars[i + 1] == " " || chars[i + 1] == "\t" {
                let key = String(chars[..<i]).trimmingCharacters(in: .whitespaces)
                return key.isEmpty ? nil : (key, String(chars[(i + 1)...]))
            }
        }
        return nil
    }

    /// Cuts a plain value at its comment: a `#` at the start or after a space.
    static func strippingComment(_ text: String) -> String {
        let chars = Array(text)
        var end = chars.count
        for i in chars.indices where chars[i] == "#" && (i == 0 || chars[i - 1] == " " || chars[i - 1] == "\t") {
            end = i
            break
        }
        return String(chars[..<end]).trimmingCharacters(in: .whitespaces)
    }

    /// A plain value cannot hold `: ` — that is a mapping inside a value, which is
    /// what `title: a: b` means to YAML. Deckset's documentation says to quote it.
    static func checkPlain(_ text: String, line: Int) throws {
        if text.contains(": ") || text.contains(":\t") || text.hasSuffix(":") {
            throw YAMLError(line: line, message: "a plain value cannot contain «: » (quote it)")
        }
    }

    static func isBlankOrComment(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return true }
        // The comment needs a space before it, unless it starts the remainder.
        return trimmed.hasPrefix("#") && (text.first == " " || text.first == "\t" || text.first == "#")
    }

    /// A quoted scalar starting at `start` (on the quote). Returns the value and the
    /// index after the closing quote, or nil when the text ends before it.
    static func scanQuoted(_ chars: [Character], from start: Int, line: Int) throws -> (String, Int)? {
        let quote = chars[start]
        var out = ""
        var i = start + 1
        while i < chars.count {
            let c = chars[i]
            if quote == "'" {
                if c == "'" {
                    if i + 1 < chars.count, chars[i + 1] == "'" { out.append("'"); i += 2; continue }
                    return (out, i + 1)
                }
                out.append(c)
                i += 1
                continue
            }
            if c == "\"" { return (out, i + 1) }
            if c != "\\" { out.append(c); i += 1; continue }
            guard i + 1 < chars.count else { return nil }
            let e = chars[i + 1]
            i += 2
            switch e {
            case "0": out.append("\0")
            case "a": out.append("\u{07}")
            case "b": out.append("\u{08}")
            case "t", "\t": out.append("\t")
            case "n": out.append("\n")
            case "v": out.append("\u{0B}")
            case "f": out.append("\u{0C}")
            case "r": out.append("\r")
            case "e": out.append("\u{1B}")
            case " ": out.append(" ")
            case "\"": out.append("\"")
            case "/": out.append("/")
            case "\\": out.append("\\")
            case "N": out.append("\u{85}")
            case "_": out.append("\u{A0}")
            case "L": out.append("\u{2028}")
            case "P": out.append("\u{2029}")
            case "x", "u", "U":
                let width = e == "x" ? 2 : e == "u" ? 4 : 8
                guard i + width <= chars.count,
                      let code = UInt32(String(chars[i..<(i + width)]), radix: 16),
                      let scalar = Unicode.Scalar(code) else {
                    throw YAMLError(line: line, message: "invalid escape «\\\(e)»")
                }
                out.unicodeScalars.append(scalar)
                i += width
            default:
                throw YAMLError(line: line, message: "invalid escape «\\\(e)»")
            }
        }
        return nil
    }
}

// MARK: - Flow collections

/// `[a, 'b', {c: d}]` and `{a: 1, b: [x]}`, possibly over several lines joined
/// with `\n`. Runs out of text with `Incomplete.reachedEnd`, so that the caller
/// can add the next line and try again.
private struct FlowScanner {
    enum Incomplete: Error { case reachedEnd }

    let chars: [Character]
    let line: Int
    var pos = 0

    init(chars: [Character], line: Int) {
        self.chars = chars
        self.line = line
    }

    func error(_ message: String) -> YAMLError { YAMLError(line: line, message: message) }

    mutating func document() throws -> YAMLNode {
        let node = try self.node()
        skipSpace()
        if pos < chars.count { throw error("unexpected text after the flow collection") }
        return node
    }

    mutating func skipSpace() {
        while pos < chars.count {
            let c = chars[pos]
            if c == " " || c == "\t" || c == "\n" { pos += 1; continue }
            if c == "#", pos == 0 || [" ", "\t", "\n"].contains(chars[pos - 1]) {
                while pos < chars.count, chars[pos] != "\n" { pos += 1 }
                continue
            }
            break
        }
    }

    mutating func node() throws -> YAMLNode {
        skipSpace()
        guard pos < chars.count else { throw Incomplete.reachedEnd }
        switch chars[pos] {
        case "[":
            pos += 1
            var items: [YAMLNode] = []
            while true {
                skipSpace()
                guard pos < chars.count else { throw Incomplete.reachedEnd }
                if chars[pos] == "]" { pos += 1; return .sequence(items) }
                items.append(try node())
                try separator(closing: "]")
            }
        case "{":
            pos += 1
            var entries: [YAMLEntry] = []
            while true {
                skipSpace()
                guard pos < chars.count else { throw Incomplete.reachedEnd }
                if chars[pos] == "}" { pos += 1; return .mapping(entries) }
                let keyNode = try node()
                let key: String
                switch keyNode {
                case .scalar(let s): key = s
                case .null: key = ""
                default: throw error("a flow key must be a scalar")
                }
                skipSpace()
                var value = YAMLNode.null
                if pos < chars.count, chars[pos] == ":" {
                    pos += 1
                    skipSpace()
                    guard pos < chars.count else { throw Incomplete.reachedEnd }
                    if chars[pos] != "," && chars[pos] != "}" { value = try node() }
                }
                entries.append(YAMLEntry(key: key, value: value))
                try separator(closing: "}")
            }
        case "'", "\"":
            guard let (value, end) = try Reader.scanQuoted(chars, from: pos, line: line) else {
                throw Incomplete.reachedEnd
            }
            pos = end
            return .scalar(value)
        case "*":
            throw error("aliases are not supported")
        case "!", "&":
            while pos < chars.count, ![" ", "\t", "\n"].contains(chars[pos]) { pos += 1 }
            return try node()
        case "]", "}", ",", ":":
            throw error("unexpected «\(chars[pos])»")
        default:
            return plain()
        }
    }

    /// After an item: a comma, or the closing bracket (left for the caller).
    mutating func separator(closing: Character) throws {
        skipSpace()
        guard pos < chars.count else { throw Incomplete.reachedEnd }
        if chars[pos] == "," { pos += 1; return }
        if chars[pos] == closing { return }
        throw error("expected «,» or «\(closing)»")
    }

    /// A plain scalar inside a flow collection: it ends at an indicator, at a colon
    /// followed by a space, or at a comment. Line breaks fold into spaces.
    mutating func plain() -> YAMLNode {
        var out = ""
        while pos < chars.count {
            let c = chars[pos]
            if ",[]{}".contains(c) { break }
            if c == ":", pos + 1 >= chars.count || " \t\n,]}".contains(chars[pos + 1]) { break }
            if c == "#", pos > 0, [" ", "\t", "\n"].contains(chars[pos - 1]) { break }
            out.append(c == "\n" ? " " : c)
            pos += 1
        }
        let text = out.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        if ["", "~", "null", "Null", "NULL"].contains(text) { return .null }
        return .scalar(text)
    }
}
