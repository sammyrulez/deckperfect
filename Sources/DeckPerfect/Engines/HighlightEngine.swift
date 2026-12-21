import Foundation
import JavaScriptCore

/// Syntax highlighting with highlight.js, and its 194 languages.
///
/// It runs inside `JSContext`. `CodeHighlighter`, the hand-written highlighter,
/// stays as the fallback when the bundle is missing or the language is unknown.
public final class HighlightEngine {
    public static let shared = HighlightEngine()

    /// A run of code with the role highlight.js assigned to it.
    public struct Span {
        public var text: String
        public var scope: String?
    }

    private var context: JSContext?
    private var attempted = false
    private var languages: Set<String> = []
    private var cache: [Key: [[Span]]] = [:]

    private struct Key: Hashable {
        var code: String
        var language: String
    }

    private init() {}

    public var isAvailable: Bool { loadedContext() != nil }

    public var unavailableReason: String? {
        isAvailable ? nil
            : EngineResources.missingMessage(.highlight, feature: "code highlighting")
    }

    /// `true` when highlight.js knows this language or one of its aliases.
    public func knows(_ language: String) -> Bool {
        guard loadedContext() != nil else { return false }
        return languages.contains(language.lowercased())
    }

    /// Highlights a whole block and returns it one line at a time.
    ///
    /// It works on the block, not on the single line: a multi-line string or a
    /// block comment can only be recognised by looking at the whole text.
    public func spans(in code: [String], language: String) -> [[Span]]? {
        let joined = code.joined(separator: "\n")
        let key = Key(code: joined, language: language.lowercased())
        if let cached = cache[key] { return cached }
        guard let context = loadedContext(), knows(language) else { return nil }

        context.setObject(joined, forKeyedSubscript: "deckperfectCode" as NSString)
        context.setObject(language.lowercased(), forKeyedSubscript: "deckperfectLang" as NSString)
        let result = context.evaluateScript("""
        (function () {
            try {
                return hljs.highlight(deckperfectCode,
                    { language: deckperfectLang, ignoreIllegals: true }).value;
            } catch (error) {
                return null;
            }
        })();
        """)
        guard let markup = result?.toString(), markup != "null" else { return nil }
        let parsed = HighlightEngine.parse(markup)
        cache[key] = parsed
        return parsed
    }

    private func loadedContext() -> JSContext? {
        if attempted { return context }
        attempted = true
        guard let source = EngineResources.source(for: .highlight),
              let fresh = JSContext() else { return nil }
        fresh.exceptionHandler = { _, _ in }
        fresh.evaluateScript(source)
        guard fresh.evaluateScript("typeof hljs !== 'undefined'")?.toBool() == true,
              let list = fresh.evaluateScript("""
              hljs.listLanguages().reduce(function (all, name) {
                  all.push(name);
                  var definition = hljs.getLanguage(name);
                  if (definition && definition.aliases) {
                      definition.aliases.forEach(function (alias) { all.push(alias); });
                  }
                  return all;
              }, []).join(' ');
              """)?.toString()
        else { return nil }
        languages = Set(list.split(separator: " ").map { $0.lowercased() })
        context = fresh
        return context
    }

    // MARK: - Reading the HTML highlight.js produces

    /// highlight.js returns HTML with nested `<span class="hljs-…">`.
    /// What counts here is the innermost scope: it is the one describing the run.
    public static func parse(_ markup: String) -> [[Span]] {
        var lines: [[Span]] = []
        var current: [Span] = []
        var stack: [String] = []
        var buffer = ""
        let chars = Array(markup)
        var i = 0

        func flush() {
            guard !buffer.isEmpty else { return }
            // A run containing a line break must be split: lines are the unit.
            let pieces = buffer.components(separatedBy: "\n")
            for (offset, piece) in pieces.enumerated() {
                if offset > 0 {
                    lines.append(current)
                    current = []
                }
                if !piece.isEmpty { current.append(Span(text: piece, scope: stack.last)) }
            }
            buffer = ""
        }

        while i < chars.count {
            if chars[i] == "<" {
                flush()
                var tag = ""
                i += 1
                while i < chars.count, chars[i] != ">" {
                    tag.append(chars[i])
                    i += 1
                }
                i += 1   // the `>`
                if tag.hasPrefix("/") {
                    if !stack.isEmpty { stack.removeLast() }
                } else if tag.hasPrefix("span") {
                    stack.append(HighlightEngine.scope(inTag: tag) ?? "")
                }
                continue
            }
            if chars[i] == "&" {
                flush()
                var entity = ""
                var j = i + 1
                while j < chars.count, chars[j] != ";", entity.count < 8 {
                    entity.append(chars[j])
                    j += 1
                }
                if j < chars.count, chars[j] == ";",
                   let decoded = HighlightEngine.entity(entity) {
                    current.append(Span(text: decoded, scope: stack.last))
                    i = j + 1
                    continue
                }
                buffer.append("&")
                i += 1
                continue
            }
            buffer.append(chars[i])
            i += 1
        }
        flush()
        lines.append(current)
        return lines
    }

    private static func scope(inTag tag: String) -> String? {
        guard let range = tag.range(of: "class=\"") else { return nil }
        let rest = tag[range.upperBound...]
        guard let close = rest.firstIndex(of: "\"") else { return nil }
        // `hljs-keyword`, sometimes `hljs-title function_`: the first name counts.
        let classes = rest[rest.startIndex..<close].split(separator: " ")
        guard let first = classes.first(where: { $0.hasPrefix("hljs-") }) else { return nil }
        return String(first.dropFirst(5))
    }

    private static func entity(_ name: String) -> String? {
        switch name {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos", "#39", "#x27", "#X27": return "'"
        case "nbsp": return "\u{00A0}"
        default:
            if name.hasPrefix("#x") || name.hasPrefix("#X"),
               let value = UInt32(name.dropFirst(2), radix: 16),
               let scalar = Unicode.Scalar(value) {
                return String(Character(scalar))
            }
            if name.hasPrefix("#"), let value = UInt32(name.dropFirst()),
               let scalar = Unicode.Scalar(value) {
                return String(Character(scalar))
            }
            return nil
        }
    }

    /// Reduces the ~40 highlight.js scopes to the five `codeColors` slots of the
    /// theme: `0` keyword · `1` comment · `2` string · `3` number/type ·
    /// `4` plain text. It is the mapping of the manual colouring mode.
    public static func paletteIndex(for scope: String?) -> Int {
        guard let scope, !scope.isEmpty else { return 4 }
        switch scope {
        case "keyword", "built_in", "literal", "selector-tag", "section",
             "name", "meta-keyword", "doctag", "deletion":
            return 0
        case "comment", "quote":
            return 1
        case "string", "regexp", "symbol", "char", "meta-string", "template-tag",
             "template-variable", "addition", "selector-attr", "selector-pseudo":
            return 2
        case "number", "type", "title", "class", "function", "attr", "attribute",
             "variable", "params", "meta", "tag", "property", "selector-id",
             "selector-class", "bullet", "link", "operator":
            return 3
        default:
            return 4
        }
    }
}
