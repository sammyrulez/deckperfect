import Foundation
import CryptoKit

/// Writes the theme chosen in the picker into the deck as `theme: Name, n`.
///
/// Only the leading metadata is edited, and only the theme directive in it:
/// every other byte of the file stays as it was. The line edited is the one
/// that decides the theme today — a plain command beats the frontmatter, and
/// among several the last wins — and the others, which would now contradict
/// it, are removed.
public enum ThemeDirectiveWriter {
    public enum Location: String {
        case replacedPlain = "plain"
        case replacedFrontmatter = "frontmatter"
        case insertedFrontmatter = "frontmatter-inserted"
        case insertedTop = "inserted"
    }

    public struct Result {
        public var source: String
        /// The directive written, without line ending.
        public var line: String
        public var location: Location
    }

    public struct Failure: Error, CustomStringConvertible {
        public var code: String
        public var description: String

        init(_ code: String, _ description: String) {
            self.code = code
            self.description = description
        }
    }

    public static func rewrite(_ source: String, name: String, variant: Int) throws -> Result {
        guard !name.isEmpty, name == name.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.contains(","), !name.contains(where: \.isNewline) else {
            throw Failure("INVALID_NAME", "«\(name)» cannot be written in a theme: directive")
        }
        guard variant >= 1 else { throw Failure("INVALID_NAME", "the variant is numbered from 1") }

        // The parser splits CRLF into two lines; working on LF keeps its line
        // indices aligned with ours, and the endings are put back at the end.
        let crlf = source.components(separatedBy: "\n").first?.hasSuffix("\r") ?? false
        let text = source.replacingOccurrences(of: "\r\n", with: "\n")
        let preamble = DeckParser().parse(text, baseURL: URL(fileURLWithPath: "/")).preamble
        var lines = text.components(separatedBy: "\n")
        let stripped = DeckParser.strippingComments(text).components(separatedBy: "\n")
        let directive = "theme: \(name), \(variant)"

        let location: Location
        var target: Int?
        var obsolete: [Int] = []
        if let last = preamble.plainThemeLines.last {
            location = .replacedPlain
            target = last
            obsolete = preamble.plainThemeLines.dropLast() + preamble.yamlThemeLines
            // A frontmatter left with nothing in it would no longer be read as
            // frontmatter, and its `---` would open a slide: it goes too.
            if let block = preamble.frontmatter,
               (block.lowerBound + 1..<block.upperBound).allSatisfy({
                   preamble.yamlThemeLines.contains($0) || lines[$0].trimmingCharacters(in: .whitespaces).isEmpty
               }) {
                obsolete += Array(block)
            }
        } else if let last = preamble.yamlThemeLines.last {
            location = .replacedFrontmatter
            target = last
            obsolete = Array(preamble.yamlThemeLines.dropLast())
        } else if preamble.frontmatter != nil {
            location = .insertedFrontmatter
        } else {
            location = .insertedTop
        }

        // The parser breaks lines at any newline character (a lone `\r`,
        // U+2028…), this writer only at `\n`: where they disagree before the
        // lines it edits, its indices would point at the wrong line.
        let reach = ([preamble.end, target ?? 0] + obsolete + [preamble.frontmatter?.upperBound ?? 0]).max()! + 1
        guard Array(text.components(separatedBy: .newlines).prefix(reach)) == Array(lines.prefix(reach)) else {
            throw Failure("UNUSUAL_LINE_BREAKS", "the metadata at the top of the file uses line breaks other than"
                          + " LF or CRLF: set the theme by hand")
        }

        // A directive sharing its line with a comment cannot be replaced
        // without losing the comment: better to say so than to guess.
        for index in ([target].compactMap { $0 } + obsolete) where lines[index] != stripped[index] {
            throw Failure("COMMENTED_DIRECTIVE", "line \(index + 1) mixes the theme directive with an"
                          + " HTML comment: edit it by hand")
        }

        var written = directive
        if let target {
            written = restyled(lines[target], value: "\(name), \(variant)",
                               yaml: location == .replacedFrontmatter)
            lines[target] = written
        }
        for index in Set(obsolete).sorted(by: >) { lines.remove(at: index) }
        switch location {
        case .insertedFrontmatter:
            lines.insert(directive, at: preamble.frontmatter!.upperBound)
        case .insertedTop:
            // With no metadata the blank line keeps the directive from being
            // read as the first line of the first slide.
            lines.insert(contentsOf: preamble.end == 0 ? [directive, ""] : [directive], at: 0)
        case .replacedPlain, .replacedFrontmatter:
            break
        }
        let result = lines.joined(separator: "\n")

        let before = DeckParser().parse(text, baseURL: URL(fileURLWithPath: "/"))
        let after = DeckParser().parse(result, baseURL: URL(fileURLWithPath: "/"))
        guard after.options.themeName == name, after.options.themeVariant == variant else {
            throw Failure("VERIFICATION_FAILED", "after the rewrite the deck reads theme"
                          + " «\(after.options.themeName ?? "")», variant"
                          + " \(after.options.themeVariant.map(String.init) ?? "none"): nothing was written")
        }
        // Everything but the theme must read the same: a line the parser now
        // takes for metadata, or slide text that moved, is a change the user
        // did not ask for.
        guard fingerprint(before) == fingerprint(after) else {
            throw Failure("VERIFICATION_FAILED", "adding the theme directive would change how the rest of the deck"
                          + " is read (a comment or blank line at the top of the file?): set the theme by hand")
        }
        return Result(source: crlf ? result.replacingOccurrences(of: "\n", with: "\r\n") : result,
                      line: written, location: location)
    }

    /// The directive line with a new value, written the way the author wrote
    /// the old one: the key as spelled (`Theme:`), the spacing after the
    /// colon and, in YAML, the quotes and a trailing `# comment`.
    static func restyled(_ line: String, value: String, yaml: Bool) -> String {
        guard let colon = line.firstIndex(of: ":") else { return "theme: \(value)" }
        let key = line[..<colon]
        let after = line[line.index(after: colon)...]
        let space = after.prefix { $0 == " " || $0 == "\t" }
        let gap = space.isEmpty ? " " : String(space)
        let rest = after.dropFirst(space.count)
        guard yaml else { return "\(key):\(gap)\(value)" }

        switch rest.first {
        case "\"":
            // The closing quote is the first one not escaped by a backslash.
            var index = rest.index(after: rest.startIndex)
            while index < rest.endIndex, rest[index] != "\"" {
                if rest[index] == "\\" { index = rest.index(after: index) }
                if index < rest.endIndex { index = rest.index(after: index) }
            }
            guard index < rest.endIndex else { break }
            let escaped = value.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            return "\(key):\(gap)\"\(escaped)\"\(rest[rest.index(after: index)...])"
        case "'":
            // In single quotes a quote is written twice; the first lone one closes.
            var index = rest.index(after: rest.startIndex)
            while index < rest.endIndex {
                if rest[index] == "'" {
                    let next = rest.index(after: index)
                    guard next < rest.endIndex, rest[next] == "'" else { break }
                    index = rest.index(after: next)
                } else {
                    index = rest.index(after: index)
                }
            }
            guard index < rest.endIndex else { break }
            let escaped = value.replacingOccurrences(of: "'", with: "''")
            return "\(key):\(gap)'\(escaped)'\(rest[rest.index(after: index)...])"
        default:
            break
        }
        // A plain scalar ends where a comment starts: a `#` after a space.
        var comment = ""
        if let hash = rest.indices.first(where: { rest[$0] == "#" && $0 > rest.startIndex
                                                  && (rest[rest.index(before: $0)] == " "
                                                      || rest[rest.index(before: $0)] == "\t") }) {
            let start = rest[..<hash].lastIndex { $0 != " " && $0 != "\t" }.map { rest.index(after: $0) } ?? hash
            comment = String(rest[start...])
        }
        return "\(key):\(gap)\(value)\(comment)"
    }

    /// The deck as read, theme aside.
    private static func fingerprint(_ deck: SlideDeck) -> String {
        var options = deck.options
        options.themeName = nil
        options.themeVariant = nil
        return "\(options)\n\(deck.slides)"
    }

    /// SHA-256 of the file bytes, in hex: the revision the MCP server reports.
    public static func revision(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Rewrites the file in place, atomically. With `expectedRevision` a file
    /// that changed since it was read is left alone.
    public static func write(to url: URL, name: String, variant: Int,
                             expectedRevision: String?) throws -> (Result, revision: String) {
        // Replacing a symlink would leave the file it points to unchanged.
        let url = url.resolvingSymlinksInPath()
        guard let data = FileManager.default.contents(atPath: url.path),
              let source = String(data: data, encoding: .utf8) else {
            throw Failure("UNREADABLE", "cannot read \(url.path) as UTF-8 text")
        }
        if let expectedRevision, expectedRevision != revision(of: data) {
            throw Failure("REVISION_MISMATCH", "\(url.lastPathComponent) changed since the previews were made:"
                          + " nothing was written")
        }
        let result = try rewrite(source, name: name, variant: variant)
        let output = Data(result.source.utf8)
        try output.write(to: url, options: .atomic)
        return (result, revision(of: output))
    }
}
