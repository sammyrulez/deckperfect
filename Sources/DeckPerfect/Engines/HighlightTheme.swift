import Foundation

/// A highlight.js theme read from its stylesheet.
///
/// It backs `code-background: box(name)` and `window(name)`, where both the
/// background of the panel and the syntax colours come from that theme instead
/// of the five `codeColors` of the presentation.
public struct HighlightTheme {
    public let name: String
    public let background: ColorValue
    public let foreground: ColorValue
    /// The colour per highlight.js scope, without the `hljs-` prefix.
    public let colors: [String: ColorValue]
    /// The italic scopes (comments, in many themes).
    public let italics: Set<String>

    /// The colour to use for a run, falling back to plain text.
    public func color(for scope: String?) -> ColorValue {
        guard let scope, !scope.isEmpty else { return foreground }
        if let exact = colors[scope] { return exact }
        // `title.function_` falls back to `title`, `meta-keyword` to `keyword`.
        if let dot = scope.firstIndex(of: "."), let base = colors[String(scope[..<dot])] {
            return base
        }
        if let dash = scope.lastIndex(of: "-"),
           let base = colors[String(scope[scope.index(after: dash)...])] {
            return base
        }
        return foreground
    }

    public func isItalic(_ scope: String?) -> Bool {
        guard let scope else { return false }
        return italics.contains(scope)
    }

    /// Loads a theme by name (`github-dark`, `nord`, …).
    public static func named(_ name: String) -> HighlightTheme? {
        if let cached = cache[name] { return cached }
        guard let directory = EngineResources.url(for: .highlightStyles) else { return nil }
        let file = directory.appendingPathComponent(name + ".css")
        guard let css = try? String(contentsOf: file, encoding: .utf8),
              let theme = HighlightTheme(name: name, css: css) else { return nil }
        cache[name] = theme
        return theme
    }

    /// The available names, for the error message when one is not found.
    public static var availableNames: [String] {
        guard let directory = EngineResources.url(for: .highlightStyles),
              let files = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
        else { return [] }
        return files.filter { $0.hasSuffix(".css") }
            .map { String($0.dropLast(4)) }
            .sorted()
    }

    private static var cache: [String: HighlightTheme] = [:]

    // MARK: - Reading the CSS

    public init?(name: String, css: String) {
        let stripped = HighlightTheme.removingComments(css)
        var background: ColorValue?
        var foreground: ColorValue?
        var colors: [String: ColorValue] = [:]
        var italics: Set<String> = []

        for rule in HighlightTheme.rules(in: stripped) {
            let declarations = HighlightTheme.declarations(in: rule.body)
            let color = declarations["color"].flatMap(ColorValue.init(css:))
            let fill = declarations["background"].flatMap(ColorValue.init(css:))
                ?? declarations["background-color"].flatMap(ColorValue.init(css:))
            let italic = declarations["font-style"] == "italic"

            for selector in rule.selectors {
                // `.hljs-keyword`, `.hljs-meta .hljs-keyword`, `.hljs-title.class_`:
                // the last `.hljs-…` of the selector counts, as the most specific one.
                let pieces = selector.split(separator: " ")
                guard let last = pieces.last else { continue }
                let classes = last.split(separator: ".").map(String.init)

                if selector.trimmingCharacters(in: .whitespaces) == ".hljs" {
                    if let color { foreground = color }
                    if let fill { background = fill }
                    continue
                }
                guard let scope = classes.first(where: { $0.hasPrefix("hljs-") })?
                    .dropFirst(5) else { continue }
                let key = String(scope)
                // The first winner stays: in hljs themes the more general rules
                // come first, and the later ones add special cases.
                if let color, colors[key] == nil { colors[key] = color }
                if italic { italics.insert(key) }
            }
        }

        guard let background, let foreground else { return nil }
        self.name = name
        self.background = background
        self.foreground = foreground
        self.colors = colors
        self.italics = italics
    }

    private static func removingComments(_ css: String) -> String {
        var out = ""
        var rest = Substring(css)
        while let open = rest.range(of: "/*") {
            out += rest[..<open.lowerBound]
            guard let close = rest[open.upperBound...].range(of: "*/") else { return out }
            rest = rest[close.upperBound...]
        }
        return out + rest
    }

    private static func rules(in css: String) -> [(selectors: [String], body: String)] {
        var out: [(selectors: [String], body: String)] = []
        var rest = Substring(css)
        while let open = rest.firstIndex(of: "{") {
            let head = rest[..<open]
            guard let close = rest[rest.index(after: open)...].firstIndex(of: "}") else { break }
            let body = rest[rest.index(after: open)..<close]
            let selectors = head.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !selectors.isEmpty { out.append((selectors, String(body))) }
            rest = rest[rest.index(after: close)...]
        }
        return out
    }

    private static func declarations(in body: String) -> [String: String] {
        var out: [String: String] = [:]
        for declaration in body.split(separator: ";") {
            let parts = declaration.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            out[parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] =
                parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return out
    }
}
