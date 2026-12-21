import Foundation
import CoreGraphics

/// A generic highlighter driven by the five `codeColors` of the theme variant,
/// that is, the manual colouring mode.
///
/// The slots, in the order they appear in the theme file:
/// `0` keyword · `1` comment · `2` string · `3` number/type · `4` plain text.
public struct CodeHighlighter {

    public enum Token {
        case plain, keyword, comment, string, number
    }

    public struct Span {
        public var range: Range<String.Index>
        public var token: Token
    }

    public init() {}

    public func colorIndex(for token: Token) -> Int {
        switch token {
        case .keyword: return 0
        case .comment: return 1
        case .string: return 2
        case .number: return 3
        case .plain: return 4
        }
    }

    public func spans(in line: String, language: String?) -> [Span] {
        let keywords = CodeHighlighter.keywords(for: language)
        var spans: [Span] = []
        var index = line.startIndex

        func isWordChar(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" || c == "$" }

        while index < line.endIndex {
            let c = line[index]

            // line comments
            if let marker = CodeHighlighter.lineCommentMarkers(for: language)
                .first(where: { line[index...].hasPrefix($0) }) {
                _ = marker
                spans.append(Span(range: index..<line.endIndex, token: .comment))
                break
            }

            // strings
            if c == "\"" || c == "'" || c == "`" {
                var end = line.index(after: index)
                while end < line.endIndex {
                    if line[end] == "\\" {
                        end = line.index(end, offsetBy: 2, limitedBy: line.endIndex) ?? line.endIndex
                        continue
                    }
                    if line[end] == c { end = line.index(after: end); break }
                    end = line.index(after: end)
                }
                spans.append(Span(range: index..<end, token: .string))
                index = end
                continue
            }

            // numbers
            if c.isNumber {
                var end = index
                while end < line.endIndex, line[end].isNumber || line[end] == "." || line[end] == "_" {
                    end = line.index(after: end)
                }
                spans.append(Span(range: index..<end, token: .number))
                index = end
                continue
            }

            // words
            if isWordChar(c) {
                var end = index
                while end < line.endIndex, isWordChar(line[end]) { end = line.index(after: end) }
                let word = String(line[index..<end])
                if keywords.contains(word) {
                    spans.append(Span(range: index..<end, token: .keyword))
                }
                index = end
                continue
            }

            index = line.index(after: index)
        }
        return spans
    }

    static func lineCommentMarkers(for language: String?) -> [String] {
        switch (language ?? "").lowercased() {
        case "python", "py", "ruby", "rb", "shell", "sh", "bash", "zsh", "yaml", "yml", "toml", "r":
            return ["#"]
        case "sql": return ["--"]
        case "lisp", "clojure", "scheme": return [";"]
        case "html", "xml", "markdown", "md": return []
        default: return ["//"]
        }
    }

    static func keywords(for language: String?) -> Set<String> {
        let common: Set<String> = [
            "if", "else", "for", "while", "return", "break", "continue", "switch", "case",
            "default", "do", "try", "catch", "throw", "finally", "new", "delete", "class",
            "struct", "enum", "interface", "extends", "implements", "import", "export",
            "from", "as", "in", "of", "is", "null", "nil", "true", "false", "this", "self",
            "super", "static", "public", "private", "protected", "internal", "final",
            "const", "let", "var", "func", "function", "def", "lambda", "async", "await",
            "yield", "and", "or", "not", "with", "pass", "raise", "end", "module", "type",
            "protocol", "extension", "guard", "defer", "where", "throws", "init", "deinit",
            "typealias", "actor", "mutating", "override", "some", "any", "package",
            "void", "int", "double", "float", "bool", "string", "char", "long", "short",
        ]
        switch (language ?? "").lowercased() {
        case "swift":
            return common.union(["Int", "String", "Double", "Bool", "Array", "Dictionary",
                                 "Optional", "Set", "indirect", "lazy", "weak", "unowned"])
        case "go":
            return common.union(["go", "defer", "chan", "range", "select", "map", "package"])
        case "rust":
            return common.union(["fn", "impl", "trait", "mut", "pub", "crate", "mod",
                                 "match", "use", "ref", "dyn", "unsafe"])
        default:
            return common
        }
    }
}
