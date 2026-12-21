import Foundation

/// A Sundown-style inline parser: a linear scan with delimiters, deliberately
/// not CommonMark.
public struct InlineParser {
    public init() {}

    public func parse(_ source: String) -> [Inline] {
        var scalars = Array(source)
        return parse(&scalars, from: 0, to: scalars.count).nodes
    }

    private struct Result {
        var nodes: [Inline]
        var end: Int
    }

    /// `stopAt` lets the recursive caller stop on a closing delimiter.
    private func parse(_ chars: inout [Character], from start: Int, to end: Int,
                       stopAt closer: [Character]? = nil) -> Result {
        var nodes: [Inline] = []
        var buffer = ""
        var i = start

        func flush() {
            if !buffer.isEmpty {
                nodes.append(.text(buffer))
                buffer = ""
            }
        }

        while i < end {
            let c = chars[i]

            // Closing delimiter requested by the caller
            if let closer, matches(chars, at: i, end: end, token: closer) {
                flush()
                return Result(nodes: nodes, end: i + closer.count)
            }

            switch c {
            case "\\" where i + 1 < end:
                buffer.append(chars[i + 1]); i += 2; continue

            case "`":
                // code span: count the opening backticks
                var ticks = 0
                while i + ticks < end, chars[i + ticks] == "`" { ticks += 1 }
                let fence = Array(repeating: Character("`"), count: ticks)
                if let close = find(chars, from: i + ticks, to: end, token: fence) {
                    flush()
                    let code = String(chars[(i + ticks)..<close])
                    nodes.append(.code(code.trimmingCharacters(in: .whitespaces)))
                    i = close + ticks
                    continue
                }

            case "*", "_":
                let double = i + 1 < end && chars[i + 1] == c
                let token: [Character] = double ? [c, c] : [c]
                // An opening delimiter cannot be followed by a space.
                let nextIndex = i + token.count
                let opensWell = nextIndex < end && !chars[nextIndex].isWhitespace
                if opensWell, let _ = find(chars, from: nextIndex, to: end, token: token) {
                    flush()
                    let inner = parse(&chars, from: nextIndex, to: end, stopAt: token)
                    nodes.append(double ? .strong(inner.nodes) : .emphasis(inner.nodes))
                    i = inner.end
                    continue
                }

            case "~" where i + 1 < end && chars[i + 1] == "~":
                let token: [Character] = ["~", "~"]
                if find(chars, from: i + 2, to: end, token: token) != nil {
                    flush()
                    let inner = parse(&chars, from: i + 2, to: end, stopAt: token)
                    nodes.append(.strikethrough(inner.nodes))
                    i = inner.end
                    continue
                }

            case "!" where i + 1 < end && chars[i + 1] == "[":
                if let link = parseBracketed(chars, from: i + 1, to: end) {
                    flush()
                    nodes.append(.image(ImageRef(url: link.destination, alt: link.label)))
                    i = link.end
                    continue
                }

            case "[":
                // Footnote reference: [^name]
                if i + 1 < end, chars[i + 1] == "^",
                   let close = find(chars, from: i + 2, to: end, token: ["]"]) {
                    flush()
                    nodes.append(.footnoteReference(String(chars[(i + 2)..<close])))
                    i = close + 1
                    continue
                }
                if let link = parseBracketed(chars, from: i, to: end) {
                    flush()
                    var labelChars = Array(link.label)
                    let children = parse(&labelChars, from: 0, to: labelChars.count).nodes
                    nodes.append(.link(children: children, url: link.destination))
                    i = link.end
                    continue
                }

            case "\n":
                // A hand-written line break inside a paragraph is honoured.
                flush()
                nodes.append(.lineBreak)
                i += 1
                continue

            case "<":
                if let after = lineBreakTagEnd(chars, at: i, to: end) {
                    flush()
                    nodes.append(.lineBreak)
                    i = after
                    continue
                }
                if let anchor = anchorTag(chars, at: i, to: end) {
                    flush()
                    nodes.append(.anchor(anchor.name))
                    i = anchor.end
                    continue
                }

            case "$" where i + 1 < end && chars[i + 1] == "$":
                // `$$a$$` inside a sentence: the formula follows the surrounding text.
                if let close = find(chars, from: i + 2, to: end, token: ["$", "$"]) {
                    let tex = String(chars[(i + 2)..<close])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !tex.isEmpty {
                        flush()
                        nodes.append(.math(tex))
                        i = close + 2
                        continue
                    }
                }

            case ":":
                if let match = emojiMatch(chars, at: i, to: end) {
                    buffer.append(match.text)
                    i = match.end
                    continue
                }

            default:
                break
            }

            buffer.append(c)
            i += 1
        }

        flush()
        return Result(nodes: nodes, end: end)
    }

    /// `<br>`, `<br/>`, `<br />`: the only way to break a line in a header or a
    /// footer, where a real line break is not possible.
    private func lineBreakTagEnd(_ chars: [Character], at start: Int, to end: Int) -> Int? {
        var i = start + 1
        guard i + 1 < end,
              chars[i] == "b" || chars[i] == "B",
              chars[i + 1] == "r" || chars[i + 1] == "R" else { return nil }
        i += 2
        while i < end, chars[i] == " " { i += 1 }
        if i < end, chars[i] == "/" { i += 1 }
        guard i < end, chars[i] == ">" else { return nil }
        return i + 1
    }

    /// Recognises `<a name="x"/>`, with or without the slash, with single or
    /// double quotes, and swallows the `</a>` that may follow. It is the
    /// documented syntax for declaring the destination of a slide-to-slide link.
    private func anchorTag(_ chars: [Character], at start: Int,
                           to end: Int) -> (name: String, end: Int)? {
        var i = start + 1
        guard i < end, chars[i] == "a" || chars[i] == "A" else { return nil }
        i += 1
        guard i < end, chars[i].isWhitespace else { return nil }
        var inside = ""
        while i < end, chars[i] != ">" {
            inside.append(chars[i])
            i += 1
        }
        guard i < end else { return nil }
        i += 1
        guard let name = attributeValue(in: inside, key: "name")
            ?? attributeValue(in: inside, key: "id"), !name.isEmpty else { return nil }
        // `<a name="x"></a>`: the empty closing tag must not end up in the text.
        var after = i
        while after < end, chars[after].isWhitespace, chars[after] != "\n" { after += 1 }
        let closing = Array("</a>")
        if after + closing.count <= end,
           String(chars[after..<(after + closing.count)]).lowercased() == "</a>" {
            i = after + closing.count
        }
        return (name, i)
    }

    /// Extracts `key="value"` from a list of HTML attributes.
    private func attributeValue(in attributes: String, key: String) -> String? {
        let chars = Array(attributes)
        let needle = Array(key.lowercased())
        var i = 0
        while i + needle.count < chars.count {
            guard String(chars[i..<(i + needle.count)]).lowercased() == key.lowercased(),
                  i == 0 || chars[i - 1].isWhitespace else { i += 1; continue }
            var j = i + needle.count
            while j < chars.count, chars[j].isWhitespace { j += 1 }
            guard j < chars.count, chars[j] == "=" else { i += 1; continue }
            j += 1
            while j < chars.count, chars[j].isWhitespace { j += 1 }
            guard j < chars.count else { return nil }
            let quote = chars[j]
            if quote == "\"" || quote == "'" {
                j += 1
                var value = ""
                while j < chars.count, chars[j] != quote { value.append(chars[j]); j += 1 }
                return value
            }
            var value = ""
            while j < chars.count, !chars[j].isWhitespace, chars[j] != "/" {
                value.append(chars[j]); j += 1
            }
            return value
        }
        return nil
    }

    /// `:smile:` in the Slack style. An unknown name consumes nothing, so
    /// `at 10:30: we leave` stays exactly what it is.
    private func emojiMatch(_ chars: [Character], at start: Int,
                            to end: Int) -> (text: String, end: Int)? {
        var i = start + 1
        var name = ""
        while i < end, chars[i] != ":" {
            guard EmojiShortcodes.isNameCharacter(chars[i]),
                  name.count < EmojiShortcodes.maximumNameLength else { return nil }
            name.append(chars[i])
            i += 1
        }
        guard i < end, !name.isEmpty,
              let emoji = EmojiShortcodes.emoji(for: name) else { return nil }
        return (emoji, i + 1)
    }

    private struct Bracketed {
        var label: String
        var destination: String
        var end: Int
    }

    /// Parses `[label](destination)` starting from the opening square bracket.
    private func parseBracketed(_ chars: [Character], from start: Int, to end: Int) -> Bracketed? {
        guard start < end, chars[start] == "[" else { return nil }
        var depth = 0
        var labelEnd = -1
        var i = start
        while i < end {
            if chars[i] == "[" { depth += 1 }
            else if chars[i] == "]" {
                depth -= 1
                if depth == 0 { labelEnd = i; break }
            }
            i += 1
        }
        guard labelEnd > start, labelEnd + 1 < end, chars[labelEnd + 1] == "(" else { return nil }
        var parenDepth = 0
        var destEnd = -1
        i = labelEnd + 1
        while i < end {
            if chars[i] == "(" { parenDepth += 1 }
            else if chars[i] == ")" {
                parenDepth -= 1
                if parenDepth == 0 { destEnd = i; break }
            }
            i += 1
        }
        guard destEnd > labelEnd else { return nil }
        let label = String(chars[(start + 1)..<labelEnd])
        var destination = String(chars[(labelEnd + 2)..<destEnd]).trimmingCharacters(in: .whitespaces)
        // Optional title: (url "title")
        if let space = destination.firstIndex(of: " ") {
            destination = String(destination[destination.startIndex..<space])
        }
        return Bracketed(label: label, destination: destination, end: destEnd + 1)
    }

    private func matches(_ chars: [Character], at index: Int, end: Int, token: [Character]) -> Bool {
        guard index + token.count <= end else { return false }
        for (offset, ch) in token.enumerated() where chars[index + offset] != ch { return false }
        return true
    }

    private func find(_ chars: [Character], from start: Int, to end: Int, token: [Character]) -> Int? {
        var i = start
        while i + token.count <= end {
            if chars[i] == "\\" { i += 2; continue }
            if matches(chars, at: i, end: end, token: token) { return i }
            i += 1
        }
        return nil
    }
}
